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
local function valid(v)
    return v and v:IsValid()
end
function C:Trace(e, d)
    d = d or {}
    d.event = e
    d.at = G.GetTime()
    d.seq = self.seq
    d.boss = self.inst.GUID
    d.state = self.inst.sg.currentstate.name
    self.history[#self.history + 1] = d
    if #self.history > 128 then
        table.remove(self.history, 1)
    end
    print("[ASC_BEARGER] " .. G.json.encode(d))
end
function C:Clear(v)
    if valid(v) then
        v:Remove()
    end
end
function C:ClearGround()
    for _, v in ipairs(self.clods or {}) do
        self:Clear(v)
    end
    self.clods = {}
    self:Clear(self.warning)
    self.warning = nil
end
function C:Warn(x, z, rot, lane)
    self:Clear(self.warning)
    local v = G.SpawnPrefab("asc_bearger_warning")
    v.Transform:SetPosition(x, 0, z)
    v.Transform:SetRotation(rot)
    if lane then
        v.AnimState:PlayAnimation("asc_bearger_ground_lane", true)
    end
    self.warning = v
end
function C:Damage(v, amount, skill)
    if not alive(v) or not self.inst.components.combat:CanTarget(v) then
        return
    end
    local hp = v.components.health.currenthealth
    v.components.combat:GetAttacked(self.inst, amount)
    self:Trace(
        "damage",
        { skill = skill, target = v.GUID, raw = amount, before = hp, after = v.components.health.currenthealth }
    )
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
        or not target:HasTag("player")
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    local x, z = pos(i)
    local tx, tz = pos(target)
    local d = (tx - x) ^ 2 + (tz - z) ^ 2
    if d < 9 or d > 30.25 then
        return false
    end
    self.seq = self.seq + 1
    self.active = true
    self.target = target
    self.clods = {}
    self.phase = "M1"
    self.origin = { x = x, z = z }
    self.brain_stopped = i.brain ~= nil
    if i.brain then
        i.brain:Stop()
    end
    i.components.locomotor:Stop()
    i:ClearBufferedAction()
    i:SwitchToFourFaced()
    i:SetStandState("bi")
    i:ForceFacePoint(tx, 0, tz)
    self.rot = i.Transform:GetRotation()
    self:Warn(x, z, self.rot, false)
    self:Trace("begin", { target = target.GUID, initial_distance = math.sqrt(d), natural = "native-doattack" })
    i.sg:GoToState("asc_bearger_slam")
    return true
end
function C:Lock()
    if not alive(self.target) then
        return self:Recover("target-invalid-before-M1")
    end
    local x, z = pos(self.target)
    self.inst:ForceFacePoint(x, 0, z)
    self.rot = self.inst.Transform:GetRotation()
    self:Warn(self.origin.x, self.origin.z, self.rot, false)
    self:Trace("M1-lock", { rotation = self.rot, target = self.target.GUID })
end
function C:Slam()
    if not self.active or self.phase ~= "M1" then
        return
    end
    if not alive(self.target) then
        return self:Recover("target-invalid-before-M1-release")
    end
    self:Clear(self.warning)
    self.warning = nil
    local x, z = self.origin.x, self.origin.z
    local r = self.rot * G.DEGREES
    local dx, dz = math.cos(r), -math.sin(r)
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, 5.5, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
        if v ~= self.inst and alive(v) then
            local tx, tz = pos(v)
            local vx, vz = tx - x, tz - z
            local d = math.sqrt(vx * vx + vz * vz)
            if d <= 4.8 and d > 0.1 and (vx * dx + vz * dz) / d >= math.cos(65 * G.DEGREES) then
                self:Damage(v, 100, "M1")
            end
        end
    end
    for _, side in ipairs({ -1, 1 }) do
        local v = G.SpawnPrefab("asc_bearger_clod")
        local xx, zz = x + dx * 2.8 - dz * side * 1.2, z + dz * 2.8 + dx * side * 1.2
        v.Transform:SetPosition(xx, 0, zz)
        v._bearger_owner = self.inst
        v._bearger_seq = self.seq
        self.clods[#self.clods + 1] = v
        self:Trace("clod-created", { guid = v.GUID, x = xx, z = zz, seq_owner = self.seq })
    end
    -- Released C1 art only: solid soil rises from the real impact. No delayed
    -- damage, warning mesh or collision is introduced by these short clusters.
    for row, point in ipairs({ { 2, -30 }, { 2, 30 }, { 3.4, -43 }, { 3.4, 43 }, { 4.15, 0 } }) do
        local rr, angle = point[1], point[2]
        local a = r + angle * G.DEGREES
        local v = G.SpawnPrefab("asc_bearger_slam_heave")
        v.Transform:SetPosition(x + math.cos(a) * rr, 0, z - math.sin(a) * rr)
        v.Transform:SetRotation(-a / G.DEGREES)
        v.AnimState:SetScale(row == 1 and 0.9 or 1, 1)
        v._bearger_owner = self.inst
        v._bearger_seq = self.seq
    end
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
    self:Trace("M1-release", { rotation = self.rot, damage = 100, resource_count = #self.clods })
end
function C:Connect()
    if not self.active or self.phase ~= "M1" then
        return
    end
    local t = self.target
    if not alive(t) or self.inst.components.combat.target ~= t then
        return self:Recover("E01-original-target-invalid")
    end
    local tx, tz = pos(t)
    local vx, vz = tx - self.origin.x, tz - self.origin.z
    local d = math.sqrt(vx * vx + vz * vz)
    local r = self.rot * G.DEGREES
    if d > 8 or d < 0.1 or (vx * math.cos(r) - vz * math.sin(r)) / d < math.cos(75 * G.DEGREES) then
        return self:Recover("E01-position-rejected")
    end
    local chosen, dist
    for _, v in ipairs(self.clods) do
        if alive(v) and v._bearger_owner == self.inst and v._bearger_seq == self.seq then
            local x, z = pos(v)
            local ds = (tx - x) ^ 2 + (tz - z) ^ 2
            if not dist or ds < dist then
                chosen, dist = v, ds
            end
        end
    end
    if not chosen or dist < 0.16 then
        return self:Recover("E01-no-live-resource")
    end
    local x, z = pos(chosen)
    local length = math.sqrt(dist)
    local dx, dz = (tx - x) / length, (tz - z) / length
    self.selected = chosen
    self.aim = { x = x, z = z, dx = dx, dz = dz }
    self.phase = "M2"
    local rot = -math.atan2(dz, dx) / G.DEGREES
    self.inst.Transform:SetRotation(rot)
    self:Warn(x, z, rot, true)
    self:Trace(
        "E01",
        { resource = chosen.GUID, target = t.GUID, aim = self.aim, locked_target_x = tx, locked_target_z = tz }
    )
    self.inst.sg:GoToState("asc_bearger_scoop")
end
function C:Throw()
    if not self.active or self.phase ~= "M2" then
        return
    end
    if
        not alive(self.target)
        or self.inst.components.combat.target ~= self.target
        or not alive(self.selected)
        or self.selected._bearger_seq ~= self.seq
    then
        return self:Recover("M2-prerequisite-lost")
    end
    local a = self.aim
    local seq = self.seq
    self:Clear(self.selected)
    self.selected = nil
    self:Clear(self.warning)
    self.warning = nil
    local v = G.SpawnPrefab("asc_bearger_roll")
    v.Transform:SetPosition(a.x, 0, a.z)
    v.Transform:SetRotation(-math.atan2(a.dz, a.dx) / G.DEGREES)
    v._bearger_owner = self.inst
    v._bearger_seq = seq
    v.Physics:SetMotorVelOverride(8, 0, 0)
    local born = G.GetTime()
    local hits = {}
    local live = {}
    for _, old in ipairs(self.released) do
        if valid(old) then
            live[#live + 1] = old
        end
    end
    live[#live + 1] = v
    self.released = live
    local damage = 125
    local owner = self.inst
    local next_contact = 0
    v:DoPeriodicTask(G.FRAMES, function()
        local x, z = pos(v)
        -- Engine physics supplies the trajectory; terrain terminates it.
        if G.GetTime() - born >= 1 or not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) then
            v:Remove()
            return
        end
        if G.GetTime() >= next_contact then
            next_contact = G.GetTime() + 4 * G.FRAMES
            local f = G.SpawnPrefab("asc_bearger_soil_impact")
            f.Transform:SetPosition(x, 0, z)
            f.AnimState:SetScale(0.65, 0.25)
            f.AnimState:SetMultColour(0.8, 0.6, 0.35, 0.55)
            f._bearger_owner = owner
            f._bearger_seq = seq
        end
        if not alive(owner) then
            return
        end
        for _, t in ipairs(G.TheSim:FindEntities(x, 0, z, 1.5, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
            if t ~= owner and alive(t) and not hits[t] then
                local tx, tz = pos(t)
                if (tx - x) ^ 2 + (tz - z) ^ 2 <= 0.9 ^ 2 then
                    hits[t] = true
                    self:Damage(t, damage, "M2")
                    self:Trace("roll-hit", { cast = seq, target = t.GUID, x = x, z = z })
                end
            end
        end
    end)
    self:Trace("M2-release", {
        resource_consumed = true,
        projectile = v.GUID,
        x = a.x,
        z = a.z,
        dx = a.dx,
        dz = a.dz,
        speed = 8,
        damage = damage,
    })
    self.phase = "M2-post"
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/swhoosh")
end
function C:Recover(reason)
    if not self.active then
        return
    end
    local from = self.phase
    self.phase = "recover"
    self:ClearGround()
    self.ready = G.GetTime() + 11
    self:Trace("recovery", { reason = reason, seconds = 3, from = from })
    self.inst.sg:GoToState(from == "M1" and "asc_bearger_cancel" or "asc_bearger_recover")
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
        if self.inst.sg.currentstate.name:sub(1, 12) == "asc_bearger_" then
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
    self.active = false
    self.phase = nil
    self.ready = G.GetTime() + 11
    self:ClearGround()
    if self.brain_stopped and self.inst.brain then
        self.inst.brain:Start()
    end
    self.brain_stopped = false
    self:Trace("abort", { reason = reason })
end
function M.attach(inst)
    if inst._asc_bearger_c1 then
        return
    end
    local c =
        setmetatable({ inst = inst, active = false, seq = 0, ready = 0, clods = {}, released = {}, history = {} }, C)
    inst._asc_bearger_c1 = c
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
    end)
    inst:ListenForEvent("death", function()
        c:Abort("native-death")
    end)
    inst:ListenForEvent("newstate", function(_, data)
        if not c.active then
            return
        end
        local name = inst.sg.currentstate.name
        if name:sub(1, 12) == "asc_bearger_" then
            return
        end
        if c.phase == "recover" and (name == "standing_hit" or name == "hit" or name == "idle") then
            return
        end
        c:Abort("native-state-" .. name)
    end)
    c:Trace("attached", {
        radius = inst.Physics:GetRadius(),
        query_radius = inst:GetPhysicsRadius(0),
        walk = inst.components.locomotor.walkspeed,
        run = inst.components.locomotor.runspeed,
        scale = { inst.Transform:GetScale() },
    })
end
function M.install(api)
    local S, T, E = api.State, api.TimeEvent, api.EventHandler
    local function state(name, clip, phase, events, timeout, callback)
        api.AddStategraphState(
            "bearger",
            S({
                name = name,
                tags = { "busy", "attack" },
                onenter = function(i)
                    i.components.locomotor:Stop()
                    i.AnimState:PlayAnimation(clip)
                    i.sg:SetTimeout(timeout)
                end,
                timeline = events,
                ontimeout = callback,
            })
        )
    end
    state(
        "asc_bearger_slam",
        "asc_bearger_slam",
        "M1",
        {
            T(0.8, function(i)
                i._asc_bearger_c1:Lock()
            end),
            T(1.2, function(i)
                i._asc_bearger_c1:Slam()
            end),
        },
        52 / 30,
        function(i)
            i._asc_bearger_c1:Connect()
        end
    )
    state(
        "asc_bearger_scoop",
        "asc_bearger_scoop",
        "M2",
        { T(64 / 30, function(i)
            i._asc_bearger_c1:Throw()
        end) },
        90 / 30,
        function(i)
            i._asc_bearger_c1:Recover("M2-complete")
        end
    )
    for _, v in ipairs({
        { "asc_bearger_recover", "asc_bearger_recover" },
        { "asc_bearger_cancel", "asc_bearger_cancel" },
    }) do
        api.AddStategraphState(
            "bearger",
            S({
                name = v[1],
                tags = { "busy", "caninterrupt" },
                onenter = function(i)
                    i.components.locomotor:Stop()
                    i.AnimState:PlayAnimation(v[2])
                end,
            })
        )
    end
    api.AddStategraphPostInit("bearger", function(sg)
        for _, name in ipairs({ "doattack", "locomote" }) do
            local e = sg.events[name]
            if e then
                local old = e.fn
                e.fn = function(i, data, ...)
                    local c = i._asc_bearger_c1
                    if c and c.active then
                        return
                    end
                    if name == "doattack" and c and c:Try(data and data.target) then
                        return
                    end
                    return old(i, data, ...)
                end
            end
        end
    end)
end
return M
