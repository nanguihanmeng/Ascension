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
    d.chain = "C2"
    d.state = self.inst.sg.currentstate.name
    self.history[#self.history + 1] = d
    if #self.history > 128 then
        table.remove(self.history, 1)
    end
    print("[ASC_BEARGER_C2] " .. G.json.encode(d))
end
function C:ClearWarning()
    if self.warning and self.warning:IsValid() then
        self.warning:Remove()
    end
    self.warning = nil
end
function C:Stop()
    if self.move_task then
        self.move_task:Cancel()
        self.move_task = nil
    end
    self.inst.Physics:ClearMotorVelOverride()
    self.inst.Physics:Stop()
    self.inst.components.locomotor:Stop()
end
function C:Dust(x, z, scale)
    local f = G.SpawnPrefab("asc_bearger_dust")
    f.Transform:SetPosition(x, 0, z)
    f.AnimState:SetScale(scale or 0.25, 0.18)
    f._bearger_c2_owner = self.inst
    f._bearger_c2_cast = self.seq
end
function C:Damage(v, amount, skill)
    if not alive(v) or v:HasTag("asc_bearger_resource") or not self.inst.components.combat:CanTarget(v) then
        return
    end
    local before = v.components.health.currenthealth
    v.components.combat:GetAttacked(self.inst, amount)
    self:Trace(
        "damage",
        { target = v.GUID, skill = skill, raw = amount, before = before, after = v.components.health.currenthealth }
    )
end
function C:Try(t)
    local i = self.inst
    t = t or i.components.combat.target
    local c1 = i._asc_bearger_c1
    if
        self.active
        or (c1 and c1.active)
        or G.GetTime() < self.ready
        or not alive(i)
        or i:IsAsleep()
        or not alive(t)
        or not t:HasTag("player")
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    local x, z = pos(i)
    local tx, tz = pos(t)
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 6 or d > 10 then
        return false
    end
    self.seq = self.seq + 1
    self.active = true
    self.phase = "prepare"
    self.target = t
    self.origin = { x = x, z = z }
    self.result = nil
    self.hits = {}
    self.rake_fired = false
    self.brain_stopped = i.brain ~= nil
    if i.brain then
        i.brain:Stop()
    end
    self:Stop()
    i:ClearBufferedAction()
    i:SwitchToFourFaced()
    i:SetStandState("bi")
    i:ForceFacePoint(tx, 0, tz)
    self:Trace("begin", {
        target = t.GUID,
        initial_distance = d,
        natural = "native-locomote",
        scale = { i.Transform:GetScale() },
        radius = i.Physics:GetRadius(),
    })
    i.sg:GoToState("asc_bearger_c2_prepare")
    return true
end
function C:Lock()
    if not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("target-invalid-before-lock")
    end
    local x, z = pos(self.inst)
    local tx, tz = pos(self.target)
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 0.1 then
        return self:Recover("lock-position-invalid")
    end
    self.dx, self.dz = (tx - x) / d, (tz - z) / d
    self.distance = math.max(2.5, math.min(6.8, d - 2.4))
    self.origin = { x = x, z = z }
    self.rotation = -math.atan2(self.dz, self.dx) / G.DEGREES
    self.inst.Transform:SetRotation(self.rotation)
    local f = G.SpawnPrefab("asc_bearger_warning")
    f.AnimState:PlayAnimation("asc_bearger_ground_lane", true)
    f.Transform:SetPosition(x, 0, z)
    f.Transform:SetRotation(self.rotation)
    f.AnimState:SetScale(self.distance / 8, 1.2)
    f._bearger_c2_owner = self.inst
    f._bearger_c2_cast = self.seq
    self.warning = f
    self:Trace("M4-lock", {
        target = self.target.GUID,
        x = x,
        z = z,
        dx = self.dx,
        dz = self.dz,
        distance = self.distance,
        rotation = self.rotation,
    })
end
function C:Blocked(x, z)
    -- Predict the next actual body capsule. Do not alter native collision masks
    -- or native OnCollide/workable behavior; stop before reaching workables.
    if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
        return "terrain"
    end
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 4, nil, { "FX", "INLIMBO", "DECOR", "player" })) do
        if v ~= self.inst and v.Physics and v.Physics:IsActive() and not v.components.inventoryitem then
            local vx, vz = pos(v)
            local r = 1.5 + v.Physics:GetRadius() + 0.12
            if (vx - x) ^ 2 + (vz - z) ^ 2 < r * r then
                return "entity-" .. v.GUID
            end
        end
    end
end
function C:Drive()
    if not self.active or self.phase ~= "prepare" then
        return
    end
    if not self.dx or not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("target-invalid-before-release")
    end
    self:ClearWarning()
    self.phase = "drive"
    self.born = G.GetTime()
    self.ticks = 0
    self.inst.Physics:SetMotorVelOverride(8, 0, 0)
    self:Trace(
        "M4-release",
        { dx = self.dx, dz = self.dz, speed = 8, distance = self.distance, target = self.target.GUID }
    )
    self.move_task = self.inst:DoPeriodicTask(G.FRAMES, function()
        if not self.active or self.phase ~= "drive" then
            return
        end
        local x, z = pos(self.inst)
        local progress = (x - self.origin.x) * self.dx + (z - self.origin.z) * self.dz
        local block = self:Blocked(x + self.dx * 8 * G.FRAMES, z + self.dz * 8 * G.FRAMES)
        if block then
            return self:Brake("blocked-" .. block)
        end
        if not alive(self.target) or self.inst.components.combat.target ~= self.target then
            return self:Brake("target-invalid-driving")
        end
        for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 3.2, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
            if v ~= self.inst and alive(v) and not self.hits[v] then
                local tx, tz = pos(v)
                local vx, vz = tx - x, tz - z
                local d = math.sqrt(vx * vx + vz * vz)
                if d > 0.1 and d <= 2.9 and (vx * self.dx + vz * self.dz) / d >= 0.5 then
                    self.hits[v] = true
                    self:Damage(v, 90, "M4")
                end
            end
        end
        if self.hits[self.target] then
            return self:Brake("contact")
        end
        if progress >= self.distance then
            return self:Brake("path-end")
        end
        if G.GetTime() - self.born >= 1.1 then
            return self:Brake("drive-deadline")
        end
        self.ticks = self.ticks + 1
        if self.ticks % 4 == 0 then
            self:Dust(x - self.dx * 0.6, z - self.dz * 0.6)
        end
    end)
end
function C:Brake(reason)
    if not self.active or self.phase ~= "drive" then
        return
    end
    self:Stop()
    self.phase = "brake"
    local x, z = pos(self.inst)
    self.result = {
        boss = self.inst.GUID,
        cast = self.seq,
        x = x,
        z = z,
        progress = (x - self.origin.x) * self.dx + (z - self.origin.z) * self.dz,
        reason = reason,
    }
    self:Trace("M4-stop", self.result)
    self.inst.sg:GoToState("asc_bearger_c2_brake")
end
function C:Connect()
    local r = self.result
    local t = self.target
    if not self.active or self.phase ~= "brake" then
        return
    end
    if
        not r
        or r.boss ~= self.inst.GUID
        or r.cast ~= self.seq
        or r.progress < 2
        or (r.reason ~= "contact" and r.reason ~= "path-end")
    then
        return self:Recover("E02-no-qualified-stop")
    end
    if not alive(t) or self.inst.components.combat.target ~= t then
        return self:Recover("E02-original-target-invalid")
    end
    local tx, tz = pos(t)
    local vx, vz = tx - r.x, tz - r.z
    local d = math.sqrt(vx * vx + vz * vz)
    if d < 0.1 or d > 3.6 or (vx * self.dx + vz * self.dz) / d < math.cos(70 * G.DEGREES) then
        return self:Recover("E02-position-rejected")
    end
    self.phase = "rake"
    self.rake_rot = -math.atan2(vz, vx) / G.DEGREES
    self.inst.Transform:SetRotation(self.rake_rot)
    self:Trace("E02", { target = t.GUID, stop = r, locked_x = tx, locked_z = tz, rotation = self.rake_rot })
    self.inst.sg:GoToState("asc_bearger_c2_rake")
end
function C:Rake()
    if not self.active or self.phase ~= "rake" or self.rake_fired then
        return
    end
    if not alive(self.target) or self.inst.components.combat.target ~= self.target then
        return self:Recover("M3-original-target-lost")
    end
    self.rake_fired = true
    local x, z = pos(self.inst)
    local a = self.rake_rot * G.DEGREES
    local dx, dz = math.cos(a), -math.sin(a)
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 4.5, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
        if v ~= self.inst and alive(v) then
            local tx, tz = pos(v)
            local vx, vz = tx - x, tz - z
            local d = math.sqrt(vx * vx + vz * vz)
            if d > 0.1 and d <= 4.2 and (vx * dx + vz * dz) / d >= math.cos(70 * G.DEGREES) then
                self:Damage(v, 140, "M3")
            end
        end
    end
    for _, length in ipairs({ 1.5, 2.8, 4 }) do
        for _, ang in ipairs({ -60, -30, 0, 30, 60 }) do
            local aa = a + ang * G.DEGREES
            self:Dust(x + math.cos(aa) * length, z - math.sin(aa) * length, 0.30)
        end
    end
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
    self:Trace("M3-release", { rotation = self.rake_rot, damage = 140 })
end
function C:Recover(reason)
    if not self.active or self.phase == "recover" then
        return
    end
    local from = self.phase
    self:Stop()
    self:ClearWarning()
    self.phase = "recover"
    self.ready = G.GetTime() + 12
    self:Trace("recovery", { reason = reason, from = from, seconds = 3 })
    self.inst.sg:GoToState(from == "rake" and "asc_bearger_c2_recover" or "asc_bearger_c2_cancel")
    self.reward = self.inst:DoTaskInTime(3, function()
        self.reward = nil
        if not self.active then
            return
        end
        self.active = false
        self.phase = nil
        if self.brain_stopped and self.inst.brain then
            self.inst.brain:Start()
        end
        self.brain_stopped = false
        self:Trace("finish", { reason = reason })
        if self.inst.sg.currentstate.name:sub(1, 15) == "asc_bearger_c2_" then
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
    self:Stop()
    self:ClearWarning()
    self.active = false
    self.phase = nil
    self.ready = G.GetTime() + 12
    if self.brain_stopped and self.inst.brain then
        self.inst.brain:Start()
    end
    self.brain_stopped = false
    self:Trace("abort", { reason = reason })
end
function M.attach(i)
    local c = setmetatable({ inst = i, active = false, ready = 0, seq = 0, history = {} }, C)
    i._asc_bearger_c2 = c
    i:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
    end)
    i:ListenForEvent("death", function()
        c:Abort("native-death")
    end)
    i:ListenForEvent("newstate", function()
        if not c.active then
            return
        end
        local n = i.sg.currentstate.name
        if n:sub(1, 15) == "asc_bearger_c2_" then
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
        { "prepare", 1.2, { { 0.7, "Lock" } }, "drive" },
        { "drive", 1.2, {}, "brake" },
        { "brake", 23 / 30, {}, "connect" },
        { "rake", 58 / 30, { { 32 / 30, "Rake" } }, "recover" },
    }) do
        local name, duration, timeline, next_step = spec[1], spec[2], spec[3], spec[4]
        local events = {}
        for _, v in ipairs(timeline) do
            local method = v[2]
            events[#events + 1] = T(v[1], function(i)
                i._asc_bearger_c2[method](i._asc_bearger_c2)
            end)
        end
        api.AddStategraphState(
            "bearger",
            S({
                name = "asc_bearger_c2_" .. name,
                tags = { "busy", "attack" },
                timeline = events,
                onenter = function(i)
                    i.AnimState:PlayAnimation("asc_bearger_c2_" .. name, name == "drive")
                    i.sg:SetTimeout(duration)
                    if name == "drive" then
                        i._asc_bearger_c2:Drive()
                    end
                end,
                onexit = function(i)
                    if name == "drive" then
                        i._asc_bearger_c2:Stop()
                    end
                end,
                ontimeout = function(i)
                    local c = i._asc_bearger_c2
                    if next_step == "drive" then
                        i.sg:GoToState("asc_bearger_c2_drive")
                    elseif next_step == "brake" then
                        c:Brake("drive-deadline")
                    elseif next_step == "connect" then
                        c:Connect()
                    else
                        c:Recover("M3-complete")
                    end
                end,
            })
        )
    end
    for _, name in ipairs({ "recover", "cancel" }) do
        api.AddStategraphState(
            "bearger",
            S({
                name = "asc_bearger_c2_" .. name,
                tags = { "busy", "caninterrupt" },
                onenter = function(i)
                    i.AnimState:PlayAnimation("asc_bearger_c2_" .. name)
                    i._asc_bearger_c2:Stop()
                end,
            })
        )
    end
    api.AddStategraphPostInit("bearger", function(sg)
        for _, name in ipairs({ "doattack", "locomote" }) do
            local ev = sg.events[name]
            if ev then
                local old = ev.fn
                ev.fn = function(i, data, ...)
                    local c = i._asc_bearger_c2
                    local c1 = i._asc_bearger_c1
                    if c and c.active then
                        return
                    end
                    if name == "locomote" and c and not (c1 and c1.active) and c:Try(i.components.combat.target) then
                        return
                    end
                    return old(i, data, ...)
                end
            end
        end
    end)
end
return M
