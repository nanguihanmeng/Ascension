-- Independent ordinary-Bearger catastrophe. No C1/C2/C3 resources or edges.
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
    d.chain = "M7"
    d.phase = self.phase
    d.state = self.inst.sg.currentstate.name
    self.history[#self.history + 1] = d
    if #self.history > 192 then
        table.remove(self.history, 1)
    end
    print("[ASC_BEARGER_M7] " .. G.json.encode(d))
end
function C:Stop()
    self.inst.Physics:ClearMotorVelOverride()
    self.inst.Physics:Stop()
    self.inst.components.locomotor:Stop()
end
function C:Original()
    return alive(self.target) and self.inst.components.combat.target == self.target
end
function C:Try()
    local i = self.inst
    local t = i.components.combat.target
    if
        self.active
        or G.GetTime() < self.ready
        or not alive(i)
        or i:IsAsleep()
        or not alive(t)
        or not t:HasTag("player")
        or i.components.health:GetPercent() > 0.6
        or i.sg:HasStateTag("busy")
    then
        return false
    end
    for _, k in ipairs({ "_asc_bearger_c1", "_asc_bearger_c2", "_asc_bearger_c3" }) do
        if i[k] and i[k].active then
            return false
        end
    end
    local n = i.sg.currentstate.name
    if n == "hit" or n == "standing_hit" or n == "death" or n:find("sleep") then
        return false
    end
    local x, z = pos(i)
    local tx, tz = pos(t)
    if (tx - x) ^ 2 + (tz - z) ^ 2 > 144 then
        return false
    end
    self.seq = self.seq + 1
    self.active = true
    self.target = t
    self.origin = { x = x, z = z }
    self.hits = {}
    self.released = {}
    self.fx = {}
    self.visual_tasks = {}
    self.phase = "rake"
    self.rot = i.Transform:GetRotation()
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
    self:Trace("begin", {
        target = t.GUID,
        hp = i.components.health.currenthealth,
        natural = "independent-hp60-free-body",
        x = x,
        z = z,
        rotation = self.rot,
    })
    self:Enter("rake")
    return true
end
function C:FX(name, x, z, sx, sy, alpha)
    local f = G.SpawnPrefab("asc_bearger_m7_" .. name)
    f.Transform:SetPosition(x, 0, z)
    f.AnimState:SetScale(sx, sy or sx)
    local solid = name == "plate" or name == "shear" or name == "soil"
    f._m7_colour = solid and { 0.79, 0.63, 0.40, alpha or 1 } or { 1, 0.88, 0.70, alpha or 1 }
    f.AnimState:SetMultColour(unpack(f._m7_colour))
    f._bearger_m7_owner = self.inst
    f._bearger_m7_cast = self.seq
    f._bearger_m7_stage = self.phase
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
function C:VisualLater(delay, fn)
    local seq, stage = self.seq, self.phase
    local task = self.inst:DoTaskInTime(delay, function()
        if self.active and self.seq == seq and self.phase == stage then
            fn()
        end
    end)
    self.visual_tasks[#self.visual_tasks + 1] = task
end
function C:CancelVisualTasks()
    for _, task in ipairs(self.visual_tasks or {}) do
        task:Cancel()
    end
    self.visual_tasks = {}
end
function C:Impact(stage)
    -- Three distinct depths: hard lifted earth, airborne debris, thin smoke/air.
    -- Short stagger is art only, never an extra attack or a moving hurtbox.
    local x, z = self.origin.x, self.origin.z
    local angle = self.rot * G.DEGREES
    local rows = stage == "rake" and { 3, 5.6, 8.2 } or stage == "lift" and { 7, 10.5, 14 } or { 3, 8, 13, 17 }
    for row, r in ipairs(rows) do
        local count = stage == "rake" and 5 or stage == "lift" and 10 or 12
        for j = 0, count - 1 do
            local a = stage == "rake" and angle + (-50 + j * 25) * G.DEGREES or (j + row * 0.27) * math.pi * 2 / count
            local xx, zz = x + r * math.cos(a), z - r * math.sin(a)
            local big = stage == "crash"
            self:FX((j + row) % 3 == 0 and "plate" or "shear", xx, zz, big and 2.15 or 1.45, big and 1.95 or 1.35, 1)
            if j % 2 == 0 then
                self:FX("chunks", xx, zz, big and 1.75 or 1.15, 1.3, 0.9)
            end
            if j % 3 == 0 then
                self:FX("rift", xx, zz, big and 1.65 or 1.05, 1.0, 0.85)
            end
        end
    end
    self:VisualLater(0.07, function()
        local count = stage == "rake" and 5 or stage == "lift" and 8 or 12
        for j = 0, count - 1 do
            local a = stage == "rake" and angle + (-45 + j * 22.5) * G.DEGREES or j * math.pi * 2 / count
            local r = stage == "rake" and 5.5 or stage == "lift" and 10.5 or 12.5
            local xx, zz = x + r * math.cos(a), z - r * math.sin(a)
            self:FX("soil", xx, zz, 1.3, 1.6, 0.95)
            self:FX("dig", xx, zz, 2, 2, 0.9)
            self:FX("splash", xx, zz, stage == "crash" and 1.45 or 0.85, 0.85, 0.7)
            if stage ~= "rake" then
                self:FX("fall", xx, zz, 1.7, 1.7, 0.85)
            end
        end
    end)
    self:VisualLater(0.18, function()
        local n = stage == "rake" and 3 or stage == "lift" and 5 or 8
        for j = 0, n - 1 do
            local a = stage == "rake" and angle + (-40 + j * 40) * G.DEGREES or (j + 0.5) * math.pi * 2 / n
            local r = stage == "rake" and 6 or stage == "lift" and 12 or 15
            self:FX("collapse", x + r * math.cos(a), z - r * math.sin(a), stage == "crash" and 1.6 or 1.1, 0.85, 0.42)
            self:FX("puff", x + r * math.cos(a), z - r * math.sin(a), 1.3, 1.15, 0.55)
        end
    end)
    if stage == "crash" then
        self:FX("air", x, z, 3.6, 3.6, 0.75)
        self:VisualLater(0.12, function()
            self:FX("air", x, z, 2.2, 2.2, 0.65)
        end)
    end
    if G.ShakeAllCameras then
        G.ShakeAllCameras(
            G.CAMERASHAKE.FULL,
            stage == "crash" and 0.65 or stage == "lift" and 0.3 or 0.2,
            0.035,
            stage == "crash" and 0.9 or 0.45,
            self.inst,
            32
        )
    end
    self:Trace("visual-impact", {
        style = "layered-earth-quake",
        scheduled = #self.visual_tasks,
        passive_ttl_max = 1.35,
        emission_delay_max = 0.18,
    })
end
function C:Enter(phase)
    if not self.active then
        return
    end
    if not self:Original() then
        return self:Abort("original-target-lost")
    end
    self.phase = phase
    self:Stop()
    self:Trace("stage", { stage = phase })
    self.inst.sg:GoToState("asc_bearger_m7_" .. phase)
    -- Sparse particles are preparation, never a released soil plate or damage.
    local x, z = self.origin.x, self.origin.z
    local radii = phase == "lift" and { 6, 14 } or phase == "crash" and { 5, 11, 17 } or { 2.5 }
    for _, r in ipairs(radii) do
        for j = 0, 5 do
            local a = j * math.pi / 3
            self:FX("dust", x + r * math.cos(a), z + r * math.sin(a), 0.28, 0.18, 0.32)
        end
    end
    if phase == "crash" then
        for j = 0, 5 do
            local a = j * math.pi / 3
            self:FX("haze", x + 12 * math.cos(a), z + 12 * math.sin(a), 0.6, 0.4, 0.24)
        end
    end
    self.inst.SoundEmitter:PlaySound(
        phase == "rake" and "dontstarve_DLC001/creatures/bearger/taunt" or "dontstarve_DLC001/creatures/bearger/grrrr"
    )
end
function C:Lock()
    if not self.active or self.phase ~= "rake" then
        return
    end
    if not self:Original() then
        return self:Abort("target-lost-before-lock")
    end
    local x, z = pos(self.target)
    self.inst:ForceFacePoint(x, 0, z)
    self.rot = self.inst.Transform:GetRotation()
    self:Trace("lock", { rotation = self.rot, target = self.target.GUID })
end
function C:Release(stage)
    if not self.active or self.phase ~= stage or self.released[stage] then
        return
    end
    if not self:Original() then
        return self:Abort("target-lost-before-release")
    end
    self.released[stage] = true
    local radius = stage == "rake" and 9 or stage == "lift" and 15 or 18
    local amount = stage == "rake" and 320 or stage == "lift" and 520 or 3200
    local x, z = self.origin.x, self.origin.z
    local angle = self.rot * G.DEGREES
    self.hits[stage] = self.hits[stage] or {}
    self:Trace("release", {
        stage = stage,
        x = x,
        z = z,
        radius = radius,
        inner = stage == "lift" and 6 or 0,
        halfangle = stage == "rake" and 55 or 180,
        raw = amount,
        rotation = self.rot,
    })
    for _, v in ipairs(G.TheSim:FindEntities(x, 0, z, radius + 0.5, { "_combat" }, { "FX", "INLIMBO", "playerghost" })) do
        if
            v ~= self.inst
            and alive(v)
            and not v:HasTag("asc_bearger_resource")
            and not self.hits[stage][v]
            and self.inst.components.combat:CanTarget(v)
        then
            local tx, tz = pos(v)
            local vx, vz = tx - x, tz - z
            local d = math.sqrt(vx * vx + vz * vz)
            local hit = d <= radius
                and (stage ~= "lift" or d >= 6)
                and (
                    stage ~= "rake"
                    or (d > 0.1 and (vx * math.cos(angle) - vz * math.sin(angle)) / d >= math.cos(55 * G.DEGREES))
                )
            if hit then
                self.hits[stage][v] = true
                local before = v.components.health.currenthealth
                v.components.combat:GetAttacked(self.inst, amount)
                self:Trace("damage", {
                    stage = stage,
                    target = v.GUID,
                    raw = amount,
                    before = before,
                    after = v.components.health.currenthealth,
                })
            end
        end
    end
    self:Impact(stage)
    self.inst.SoundEmitter:PlaySound("dontstarve_DLC001/creatures/bearger/groundpound")
end
function C:Recover()
    if not self.active or self.phase == "recover" then
        return
    end
    self:CancelVisualTasks()
    self.phase = "recover"
    self:Stop()
    self.ready = G.GetTime() + 60
    self:Trace("recovery", { seconds = 8 })
    self.inst.sg:GoToState("asc_bearger_m7_recover")
    self.reward = self.inst:DoTaskInTime(8, function()
        self.reward = nil
        if not self.active then
            return
        end
        self.active = false
        self.phase = nil
        self.target = nil
        if self.brain_stopped and self.inst.brain then
            self.inst.brain:Start()
        end
        self.brain_stopped = false
        self:Trace("finish")
        if self.inst.sg.currentstate.name:sub(1, 15) == "asc_bearger_m7_" then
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
    self:CancelVisualTasks()
    self:Stop()
    self.active = false
    self.phase = nil
    self.target = nil
    self.ready = G.GetTime() + 60
    if self.brain_stopped and self.inst.brain then
        self.inst.brain:Start()
    end
    self.brain_stopped = false
    self:Trace("abort", { reason = reason })
    -- Changing the SG cancels remaining timeline callbacks; no release after stop.
    local n = self.inst.sg.currentstate.name
    if reason ~= "owner-remove" and alive(self.inst) and n:sub(1, 15) == "asc_bearger_m7_" then
        self.inst.sg:GoToState("idle")
    end
end
function M.attach(i)
    if i._asc_bearger_m7 then
        return
    end
    local c = setmetatable({ inst = i, active = false, seq = 0, ready = 0, history = {}, fx = {} }, C)
    i._asc_bearger_m7 = c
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
        if n:sub(1, 15) == "asc_bearger_m7_" then
            return
        end
        if c.phase == "recover" and (n == "standing_hit" or n == "hit" or n == "idle") then
            return
        end
        c:Abort("native-state-" .. n)
    end)
    i:DoPeriodicTask(0.1, function()
        if c.active then
            if not c:Original() then
                c:Abort("original-target-lost")
            end
        else
            c:Try()
        end
    end)
end
function M.install(api)
    local S, T = api.State, api.TimeEvent
    for _, s in ipairs({ { "rake", 3.1, 2.4, "lift" }, { "lift", 3.2, 1.4, "crash" }, { "crash", 4.2, 3.2, "recover" } }) do
        local phase, duration, release, nextphase = s[1], s[2], s[3], s[4]
        local timeline = { T(release, function(i)
            i._asc_bearger_m7:Release(phase)
        end) }
        if phase == "rake" then
            timeline[#timeline + 1] = T(0.7, function(i)
                i._asc_bearger_m7:Lock()
            end)
        end
        table.sort(timeline, function(a, b)
            return a.time < b.time
        end)
        api.AddStategraphState(
            "bearger",
            S({
                name = "asc_bearger_m7_" .. phase,
                tags = { "busy", "attack" },
                timeline = timeline,
                onenter = function(i)
                    i.components.locomotor:Stop()
                    i.AnimState:PlayAnimation("asc_bearger_m7_" .. phase)
                    i.sg:SetTimeout(duration)
                end,
                ontimeout = function(i)
                    local c = i._asc_bearger_m7
                    if nextphase == "recover" then
                        c:Recover()
                    else
                        c:Enter(nextphase)
                    end
                end,
            })
        )
    end
    api.AddStategraphState(
        "bearger",
        S({
            name = "asc_bearger_m7_recover",
            tags = { "busy", "caninterrupt" },
            onenter = function(i)
                i._asc_bearger_m7:Stop()
                i.AnimState:PlayAnimation("asc_bearger_m7_recover")
            end,
        })
    )
    api.AddStategraphPostInit("bearger", function(sg)
        for _, name in ipairs({ "doattack", "locomote" }) do
            local e = sg.events[name]
            if e then
                local old = e.fn
                e.fn = function(i, data, ...)
                    local c = i._asc_bearger_m7
                    if c and (c.active or c:Try()) then
                        return
                    end
                    return old(i, data, ...)
                end
            end
        end
    end)
end
return M
