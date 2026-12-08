-- C3 owns only its brace/contact token and finite expanding wave.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local C = {}
C.__index = C
local function alive(v)
    return v
        and v:IsValid()
        and v.components.health
        and not v.components.health:IsDead()
        and not v:HasTag("playerghost")
end
local function pos(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return x, z
end
function C:Trace(e, d)
    d = d or {}
    d.event = e
    d.at = G.GetTime()
    d.seq = self.seq
    d.boss = self.inst.GUID
    d.chain = "C3"
    d.state = self.inst.sg.currentstate.name
    self.history[#self.history + 1] = d
    if #self.history > 128 then
        table.remove(self.history, 1)
    end
    print("[ASC_BEARGER_C3] " .. G.json.encode(d))
end
function C:Stop()
    self.inst.Physics:ClearMotorVelOverride()
    self.inst.Physics:Stop()
    self.inst.components.locomotor:Stop()
end
function C:FX(name, x, z, sx, sy, alpha)
    local f = G.SpawnPrefab("asc_bearger_c3_" .. name)
    f.Transform:SetPosition(x, 0, z)
    f.AnimState:SetScale(sx, sy or sx)
    f.AnimState:SetMultColour(1, 0.88, 0.69, alpha or 1)
    f._bearger_c3_owner = self.inst
    f._bearger_c3_cast = self.seq
    local live = {}
    for _, v in ipairs(self.fx) do
        if v:IsValid() then
            live[#live + 1] = v
        end
    end
    live[#live + 1] = f
    self.fx = live
    return f
end
function C:Try(t)
    local i = self.inst
    t = t or i.components.combat.target
    if
        self.active
        or G.GetTime() < self.ready
        or not alive(i)
        or i:IsAsleep()
        or not alive(t)
        or not t:HasTag("player")
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    for _, key in ipairs({ "_asc_bearger_c1", "_asc_bearger_c2" }) do
        if i[key] and i[key].active then
            return false
        end
    end
    local x, z = pos(i)
    local tx, tz = pos(t)
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 2 or d > 3.2 then
        return false
    end
    self.seq = self.seq + 1
    self.active = true
    self.phase = "brace"
    self.target = t
    self.contact = nil
    self.fired = false
    self.consumed = false
    self.wavehits = {}
    self.fx = {}
    self.brain_stopped = i.brain ~= nil
    if i.brain then
        i.brain:Stop()
    end
    self:Stop()
    i:ClearBufferedAction()
    i:SwitchToFourFaced()
    i:SetStandState("bi")
    i:ForceFacePoint(tx, 0, tz)
    self.rot = i.Transform:GetRotation()
    self.dx, self.dz = math.cos(self.rot * G.DEGREES), -math.sin(self.rot * G.DEGREES)
    self:Trace("begin", { target = t.GUID, initial_distance = d, natural = "native-doattack", rotation = self.rot })
    i.sg:GoToState("asc_bearger_c3_brace")
    return true
end
function C:Contact(d)
    if
        not self.active
        or self.phase ~= "brace"
        or self.contact
        or not d
        or d.attacker ~= self.target
        or d.projectile
    then
        return
    end
    local t = d.attacker
    if not alive(t) or not alive(self.inst) then
        return
    end
    local w = d.weapon
    if not w or not w.components.weapon or w.components.projectile or w.components.complexprojectile then
        return
    end
    local x, z = pos(self.inst)
    local tx, tz = pos(t)
    if (tx - x) ^ 2 + (tz - z) ^ 2 > 16 then
        return
    end
    self.contact =
        { boss = self.inst.GUID, cast = self.seq, target = t.GUID, at = G.GetTime(), x = tx, z = tz, weapon = w.prefab }
    self:Trace("M6-contact", self.contact)
    self:Counter()
end
function C:Counter()
    if not self.active or self.phase ~= "brace" then
        return
    end
    if not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("M6-original-target-lost")
    end
    self.phase = "counter"
    self.inst.Transform:SetRotation(self.rot)
    self:Trace("M6-counter", { reactive = self.contact ~= nil, rotation = self.rot })
    self.inst.sg:GoToState("asc_bearger_c3_counter")
end
function C:Damage(t, amount, skill)
    if
        not alive(t)
        or t == self.inst
        or t:HasTag("asc_bearger_resource")
        or not self.inst.components.combat:CanTarget(t)
    then
        return
    end
    local before = t.components.health.currenthealth
    t.components.combat:GetAttacked(self.inst, amount)
    self:Trace(
        "damage",
        { target = t.GUID, raw = amount, before = before, after = t.components.health.currenthealth, skill = skill }
    )
end
function C:Swipe()
    if not self.active or self.phase ~= "counter" or self.fired then
        return
    end
    if not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("M6-original-target-lost-before-release")
    end
    self.fired = true
    local x, z = pos(self.inst)
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 5.125, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
        if v ~= self.inst and alive(v) then
            local tx, tz = pos(v)
            local vx, vz = tx - x, tz - z
            local d = math.sqrt(vx * vx + vz * vz)
            if d > 0.1 and d <= 4.875 and (vx * self.dx + vz * self.dz) / d >= math.cos(70 * G.DEGREES) then
                self:Damage(v, 100, "M6")
            end
        end
    end
    self:FX("dust", x + self.dx * 2, z + self.dz * 2, 0.55, 0.4, 0.65)
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
    self:Trace("M6-release", { contact = self.contact ~= nil, rotation = self.rot, damage = 100, radius = 4.875 })
end
function C:Connect()
    if not self.active or self.phase ~= "counter" then
        return
    end
    local r = self.contact
    local t = self.target
    if not r or r.boss ~= self.inst.GUID or r.cast ~= self.seq or not self.fired or self.consumed then
        return self:Recover("E04-no-real-contact")
    end
    if not alive(t) or self.inst.components.combat.target ~= t or t.GUID ~= r.target then
        return self:Recover("E04-original-target-invalid")
    end
    local x, z = pos(self.inst)
    local tx, tz = pos(t)
    if (tx - x) ^ 2 + (tz - z) ^ 2 > 64 then
        return self:Recover("E04-original-target-outside")
    end
    self.consumed = true
    self.phase = "wave-pre"
    self.centre = { x = x, z = z }
    self:Trace("E04", { contact = r, target = t.GUID, x = x, z = z, inner_safe = 2.5 })
    self.inst.sg:GoToState("asc_bearger_c3_wave")
end
function C:Wave()
    if not self.active or self.phase ~= "wave-pre" then
        return
    end
    if not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("M5-original-target-lost-before-release")
    end
    self.phase = "wave"
    self.waveborn = G.GetTime()
    local seq = self.seq
    local x, z = self.centre.x, self.centre.z
    local ring = self:FX("ring", x, z, 0.6, 0.6, 0.55)
    self.ring = ring
    self.lastband = -1
    self:FX("dust", x + self.dx, z + self.dz, 0.7, 0.5, 0.55)
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    self:Trace(
        "M5-release",
        { x = x, z = z, start_radius = 3, end_radius = 7, width = 1.35, speed = 7.5, damage = 130, inner_safe = 2.5 }
    )
    local function tick()
        if not self.active or self.seq ~= seq or self.phase ~= "wave" then
            return
        end
        local age = G.GetTime() - self.waveborn
        if age >= 4 / 7.5 then
            self:EndWave()
            self.phase = "wave-settle"
            self:Trace("M5-wave-end", { seconds = age, damage_finished = true })
            return
        end
        local radius = 3 + age * 7.5
        if ring:IsValid() then
            ring.AnimState:SetScale(radius / 5, radius / 5)
        end
        local band = math.floor(age / 0.22)
        if band ~= self.lastband then
            self.lastband = band
            for j = 0, 7 do
                local a = (j + band * 0.5) * 2 * math.pi / 8
                local xx, zz = x + radius * math.cos(a), z + radius * math.sin(a)
                self:FX("chunks", xx, zz, 1.3, 1.3, 0.85)
                if j % 2 == 0 then
                    self:FX("heave", xx, zz, 1, 1, 1)
                end
            end
        end
        for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 7.8, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
            if v ~= self.inst and alive(v) and not self.wavehits[v] then
                local tx, tz = pos(v)
                local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
                if d >= 2.5 and math.abs(d - radius) <= 0.675 then
                    self.wavehits[v] = true
                    self:Damage(v, 130, "M5")
                end
            end
        end
    end
    tick()
    if self.phase == "wave" then
        self.wave_task = self.inst:DoPeriodicTask(G.FRAMES, tick)
    end
end
function C:EndWave()
    if self.wave_task then
        self.wave_task:Cancel()
        self.wave_task = nil
    end
end
function C:Recover(reason)
    if not self.active or self.phase == "recover" then
        return
    end
    local from = self.phase
    self:EndWave()
    self:Stop()
    self.phase = "recover"
    self.ready = G.GetTime() + 13
    self:Trace("recovery", { reason = reason, from = from, seconds = 3 })
    self.inst.sg:GoToState(
        (from == "wave" or from == "wave-settle") and "asc_bearger_c3_recover" or "asc_bearger_c3_cancel"
    )
    self.reward = self.inst:DoTaskInTime(3, function()
        self.reward = nil
        if not self.active then
            return
        end
        self.active = false
        self.phase = nil
        self.contact = nil
        if self.brain_stopped and self.inst.brain then
            self.inst.brain:Start()
        end
        self.brain_stopped = false
        self:Trace("finish", { reason = reason })
        if self.inst.sg.currentstate.name:sub(1, 15) == "asc_bearger_c3_" then
            self.inst.sg:GoToState("idle")
        end
    end)
end
function C:Abort(reason)
    if not self.active then
        return
    end
    if self.reward then
        self.reward:Cancel()
        self.reward = nil
    end
    self:EndWave()
    self:Stop()
    self.active = false
    self.phase = nil
    self.contact = nil
    self.ready = G.GetTime() + 13
    if self.brain_stopped and self.inst.brain then
        self.inst.brain:Start()
    end
    self.brain_stopped = false
    self:Trace("abort", { reason = reason })
end
function M.attach(i)
    local c = setmetatable({ inst = i, seq = 0, active = false, ready = 0, history = {}, fx = {} }, C)
    i._asc_bearger_c3 = c
    i:ListenForEvent("attacked", function(_, d)
        c:Contact(d)
    end)
    i:ListenForEvent("death", function()
        c:Abort("native-death")
    end)
    i:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
    end)
    i:ListenForEvent("newstate", function()
        if not c.active then
            return
        end
        local n = i.sg.currentstate.name
        if n:sub(1, 15) == "asc_bearger_c3_" then
            return
        end
        if c.phase == "recover" and (n == "standing_hit" or n == "hit" or n == "idle") then
            return
        end
        c:Abort("native-state-" .. n)
    end)
end
function M.install(api)
    local S, T = api.State, api.TimeEvent
    for _, spec in ipairs({
        { "brace", 1.3, {}, "Counter" },
        { "counter", 31 / 30, { { 0.6, "Swipe" } }, "Connect" },
        { "wave", 2, { { 1.1, "Wave" } }, "Recover" },
    }) do
        local n, duration, timeline, nextfn = spec[1], spec[2], spec[3], spec[4]
        local events = {}
        for _, v in ipairs(timeline) do
            local method = v[2]
            events[#events + 1] = T(v[1], function(i)
                i._asc_bearger_c3[method](i._asc_bearger_c3)
            end)
        end
        api.AddStategraphState(
            "bearger",
            S({
                name = "asc_bearger_c3_" .. n,
                tags = { "busy", "attack" },
                timeline = events,
                onenter = function(i)
                    i._asc_bearger_c3:Stop()
                    i.AnimState:PlayAnimation("asc_bearger_c3_" .. n)
                    i.sg:SetTimeout(duration)
                end,
                ontimeout = function(i)
                    local c = i._asc_bearger_c3
                    c[nextfn](c, c.phase == "wave-settle" and "M5-complete" or "M5-deadline")
                end,
            })
        )
    end
    for _, n in ipairs({ "recover", "cancel" }) do
        api.AddStategraphState(
            "bearger",
            S({
                name = "asc_bearger_c3_" .. n,
                tags = { "busy", "caninterrupt" },
                onenter = function(i)
                    i._asc_bearger_c3:Stop()
                    i.AnimState:PlayAnimation("asc_bearger_c3_" .. n)
                end,
            })
        )
    end
    api.AddStategraphPostInit("bearger", function(sg)
        for _, n in ipairs({ "doattack", "locomote" }) do
            local event = sg.events[n]
            if event then
                local old = event.fn
                event.fn = function(i, data, ...)
                    local c = i._asc_bearger_c3
                    if c and c.active then
                        return
                    end
                    if n == "doattack" and c and c:Try(data and data.target) then
                        return
                    end
                    return old(i, data, ...)
                end
            end
        end
    end)
end
return M
