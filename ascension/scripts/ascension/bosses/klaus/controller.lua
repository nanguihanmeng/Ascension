-- Klaus-only C1 slice. Other roots remain unavailable until the first live gate.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
local C = {}
C.__index = C
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead()
end
local function pos(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return x, z
end
local function magic(e)
    return valid(e)
        and e.sg
        and (e.sg.currentstate.name:sub(1, 6) == "magic_" or e.sg.currentstate.name:sub(1, 13) == "asc_kl_magic_")
end
function C:Trace(event, row)
    row = row or {}
    row.event = event
    row.at = G.GetTime()
    row.boss = self.inst.GUID
    row.cast = self.cast
    row.chain = self.chain or "C1"
    row.phase = self.phase
    self.history[#self.history + 1] = row
    if #self.history > 192 then
        table.remove(self.history, 1)
    end
    print("[ASC_KL] " .. G.json.encode(row))
end
function C:At(u, v)
    local r = self.angle * G.DEGREES
    local x, z = pos(self.inst)
    return x + math.cos(r) * u + math.sin(r) * v, z - math.sin(r) * u + math.cos(r) * v
end
function C:CountResources()
    local n = 0
    for _, e in ipairs(self.objects) do
        if valid(e) then
            n = n + 1
        end
    end
    return n
end
function C:CountAttacks()
    local n = 0
    for _, r in ipairs(self.fronts) do
        if valid(r.fx) and G.GetTime() < r.until_at then
            n = n + 1
        end
    end
    return n
end
function C:Source(e)
    return alive(e) and not e._asc_kl_closed and e._asc_kl_owner == self.inst and e._asc_kl_cast == self.cast
end
function C:DeerReady(e, allow_busy)
    if not alive(e) or e.gem ~= "red" or not e.sg or not e.components.entitytracker then
        return false
    end
    local c = e.components
    return e.components.entitytracker:GetEntity("keeper") == self.inst
        and self.inst.components.commander:IsSoldier(e)
        and not (e.shouldavoidmagic or c.health.takingfiredamage or (c.hauntable and c.hauntable.panic) or (c.sleeper and c.sleeper:IsAsleep()) or (c.freezable and c.freezable:IsFrozen()) or (c.burnable and c.burnable:IsBurning()))
        and (allow_busy or not e.sg:HasStateTag("busy"))
end
function C:FindRed()
    for _, e in ipairs(self.inst.components.commander:GetAllSoldiers()) do
        if self:DeerReady(e, false) and e:FindCastTargets() then
            return e
        end
    end
end
function C:Spawn(name, x, z)
    if self:CountResources() >= 32 then
        self:Trace("resource-cap", { name = name })
        return
    end
    local e = G.SpawnPrefab(name)
    if not e then
        self:Trace("spawn-failed", { name = name })
        return
    end
    e.Transform:SetPosition(x, 0, z)
    e._asc_kl_owner = self.inst
    e._asc_kl_cast = self.cast
    self.objects[#self.objects + 1] = e
    return e
end
function C:After(delay, fn)
    local cast = self.cast
    local record = {}
    self.tasks[#self.tasks + 1] = record
    record.task = self.inst:DoTaskInTime(delay, function()
        record.task = nil
        if self.active and self.cast == cast and alive(self.inst) and alive(self.target) then
            fn()
        end
    end)
end
function C:OrdinaryScaledDamage(raw)
    return self.chain == "M7" and raw or raw * 2.5
end
function C:Damage(dealer, test, token, raw, region)
    if not alive(dealer) or not alive(self.inst) then
        return
    end
    local seen = self.hits[token] or {}
    self.hits[token] = seen
    local x, z = pos(self.inst)
    if region then
        x, z = region.x, region.z
    end
    for _, e in
        ipairs(
            G.TheSim:FindEntities(
                x,
                0,
                z,
                region and region.radius or 10,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "deergemresistance", "asc_kl_resource" }
            )
        )
    do
        if
            alive(e)
            and e ~= self.inst
            and e.components.combat
            and not seen[e.GUID]
            and dealer.components.combat:CanTarget(e)
            and test(e)
        then
            seen[e.GUID] = true
            local combat = dealer.components.combat
            local old, range = combat.defaultdamage, combat.ignorehitrange
            local before = e.components.health.currenthealth
            combat:SetDefaultDamage(self:OrdinaryScaledDamage(raw or old))
            combat.ignorehitrange = true
            local ok, err = pcall(combat.DoAttack, combat, e)
            combat:SetDefaultDamage(old)
            combat.ignorehitrange = range
            self:Trace("damage", {
                dealer = dealer.GUID,
                target = e.GUID,
                token = token,
                before = before,
                after = valid(e) and e.components.health.currenthealth or false,
                ok = ok,
            })
            if not ok then
                error(err)
            end
        end
    end
end
function C:Claw(side, index)
    local x, z = pos(self.inst)
    local angle = (self.angle + side * 28) * G.DEGREES
    local ux, uz = math.cos(angle), -math.sin(angle)
    local radius = self.inst.hit_range or G.TUNING.KLAUS_HIT_RANGE
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/swipe")
    self.inst:DoFoleySounds()
    self:Trace(
        "M1-claw",
        { index = index, x = x, z = z, angle = self.angle + side * 28, radius = radius, halfangle = 55 }
    )
    self:Damage(self.inst, function(e)
        local ex, ez = pos(e)
        local dx, dz = ex - x, ez - z
        local d = math.sqrt(dx * dx + dz * dz)
        return d <= radius + e:GetPhysicsRadius(0) and (d < 0.05 or (dx * ux + dz * uz) / d >= math.cos(55 * G.DEGREES))
    end, "M1-" .. index)
    local ix, iz = self:At(3.3, index == 2 and 1.2 or -1.2)
    self:Spawn("asc_kl_impact", ix, iz)
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/step", nil, 0.8)
    G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.22, 0.025, 0.12, self.inst, 20)
    if index == 2 then
        self:LandAnchor()
    end
end
function C:LandAnchor()
    local x, z = self:At(3.3, 1.2)
    if not G.TheWorld.Map:IsPassableAtPoint(x, 0, z) or G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z)) then
        self:Trace("anchor-ground-rejected", { x = x, z = z })
        return
    end
    local a = self:Spawn("asc_kl_anchor", x, z)
    if not a then
        return
    end
    self.anchor = a
    a._asc_kl_controller = self
    a.Transform:SetRotation(self.angle)
    local bx, bz = self:At(0.9, 0)
    self.line = { ax = x, az = z, bx = bx, bz = bz }
    for i = 1, 5 do
        local t = i / 6
        local link = self:Spawn("asc_kl_link", x + (bx - x) * t, z + (bz - z) * t)
        if link then
            link.Transform:SetRotation(self.angle)
        end
    end
    self:Trace("anchor-created", {
        entity = a.GUID,
        x = x,
        z = z,
        health = a.components.health.currenthealth,
        lifetime = 18,
        origin = "actual-second-claw",
        source_cast = self.cast,
    })
end
function C:AnchorLost(e, reason)
    if e ~= self.anchor or not self.active then
        return
    end
    self:CancelBranch("anchor-" .. reason)
end
function C:CancelBranch(reason)
    if self.branch_cancelled then
        return
    end
    self.branch_cancelled = true
    local pending = 5 - (self.emitted or 0)
    if self.lease then
        self.lease.revoked = true
    end
    self:Trace("branch-cancel", {
        reason = reason,
        source = valid(self.anchor) and self.anchor.GUID or false,
        emitted = self.emitted or 0,
        cancelled_pending = pending,
        already_issued = self:CountAttacks(),
    })
    -- Already-issued fronts expire on their own fixed deadline, never extend.
    self.fire_done = true
end
function C:PermitValid(lease)
    return self.active
        and self.lease == lease
        and lease.cast == self.cast
        and not lease.revoked
        and alive(self.inst)
        and alive(self.target)
        and self:Source(lease.anchor)
        and self:DeerReady(lease.deer, true)
        and not self.inst.sg.mem.wantstotransition
        and not self.inst.components.health:IsDead()
        and self.inst:IsUnchained() == lease.unchained
end
function C:NativeDoCast(deer, lease)
    -- A stale capability may never cancel a different, current cast.
    if self.lease ~= lease or lease.cast ~= self.cast or deer ~= lease.deer then
        return nil
    end
    if lease.called then
        return nil
    end
    if not self:PermitValid(lease) then
        self:CancelBranch("native-cast-ineligible")
        return nil
    end
    lease.called = true
    local timer = deer.components.timer
    timer:StopTimer("deercast_cd")
    timer:StartTimer("deercast_cd", deer.castcd)
    self:Trace("deer-cast-authorized", {
        deer = deer.GUID,
        gem = deer.gem,
        keeper = self.inst.GUID,
        source = lease.anchor.GUID,
        native_state = deer.sg.currentstate.name,
        release_once = true,
    })
    local spell = {}
    function spell:IsValid()
        return not lease.revoked and valid(lease.anchor)
    end
    function spell:TriggerFX()
        if lease.triggered then
            return
        end
        lease.triggered = true
        if self.controller.lease ~= lease or self.controller.cast ~= lease.cast then
            return
        end
        if not self.controller:PermitValid(lease) then
            self.controller:CancelBranch("trigger-ineligible")
            return
        end
        self.controller:Fire(lease)
    end
    spell.controller = self
    return { spell }
end
function C:Fire(lease)
    self.phase = "M2-fire"
    self.emitted = 0
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/fire_circle_LP", "asc_kl_fire", 0.45)
    local line = self.line
    for index = 1, 5 do
        self:After((index - 1) * 0.4, function()
            if not self:PermitValid(lease) then
                self:CancelBranch("branch-ineligible")
                return
            end
            local t = (index - 0.5) / 5
            local x, z = line.ax + (line.bx - line.ax) * t, line.az + (line.bz - line.az) * t
            local fx = self:Spawn("asc_kl_fire", x, z)
            if not fx then
                self:CancelBranch("spawn-failed")
                return
            end
            self:Spawn("asc_kl_flame", x, z)
            for _, link in ipairs(self.objects) do
                if valid(link) and link.prefab == "asc_kl_link" then
                    local lx, lz = pos(link)
                    if (lx - x) ^ 2 + (lz - z) ^ 2 < 1 then
                        link._asc_kl_heat_until = G.GetTime() + 0.65
                        link.AnimState:SetAddColour(0.9, 0.3, 0.03, 0)
                        self:After(0.67, function()
                            if valid(link) and G.GetTime() >= (link._asc_kl_heat_until or 0) then
                                link.AnimState:SetAddColour(0, 0, 0, 0)
                            end
                        end)
                    end
                end
            end
            local record = { fx = fx, until_at = G.GetTime() + 0.65 }
            self.fronts[#self.fronts + 1] = record
            self.emitted = self.emitted + 1
            self:Trace("fire-segment", {
                index = index,
                source = lease.anchor.GUID,
                deer = lease.deer.GUID,
                entity = fx.GUID,
                x = x,
                z = z,
                radius = 0.8,
                until_at = record.until_at,
            })
            local cast = self.cast
            local function hit()
                if not self.active or self.cast ~= cast or not alive(self.inst) or not alive(lease.deer) then
                    return
                end
                self:Damage(lease.deer, function(e)
                    local ex, ez = pos(e)
                    local r = 0.8 + e:GetPhysicsRadius(0)
                    return (ex - x) ^ 2 + (ez - z) ^ 2 <= r * r
                end, "M2-fire", 37.5)
            end
            hit()
            -- Local issued-front checks include a player entering the live front.
            for _, delay in ipairs({ 0.15, 0.3, 0.45, 0.6 }) do
                self:After(delay, hit)
            end
            if index == 5 then
                self:After(0.7, function()
                    self.fire_done = true
                end)
            end
        end)
    end
end
function C:Command()
    if not self:Source(self.anchor) then
        self:Recover("no-anchor")
        return
    end
    local deer = self:FindRed()
    if not deer then
        self:Recover("no-eligible-red")
        return
    end
    self.phase = "M2-command"
    self.deer = deer
    self.lease =
        { controller = self, cast = self.cast, deer = deer, anchor = self.anchor, unchained = self.inst:IsUnchained() }
    local x, z = pos(self.anchor)
    self.inst:ForceFacePoint(x, 0, z)
    self:Trace("command", { deer = deer.GUID, source = self.anchor.GUID, x = x, z = z, gem = "red" })
    self.inst.sg:GoToState("asc_kl_command", self)
end
function C:SendCommand()
    if not self:PermitValid(self.lease) or self.deer.sg:HasStateTag("busy") then
        self:CancelBranch("command-unavailable")
        return
    end
    local x, z = pos(self.anchor)
    self.deer:ForceFacePoint(x, 0, z)
    -- Native movement between Klaus's windup and the actual command is not
    -- an interrupted spell. Bind the deer capability only as deercast issues.
    self.deer._asc_kl_lease = self.lease
    self.lease.sent = true
    self.lease.response_deadline = G.GetTime() + 2
    self.deer:PushEvent("deercast")
    self:Trace("deer-command-received", { deer = self.deer.GUID, state = self.deer.sg.currentstate.name })
    -- PushEvent queues native SG events. Its present state is not an ack.
end
function C:PollCommand()
    if not self.active then
        return
    end
    if not alive(self.target) then
        self:Abort("target-lost", true)
        return
    end
    if self.lease and not self.branch_cancelled and not self:PermitValid(self.lease) then
        self:CancelBranch("deer-or-source-ineligible")
    end
    if
        self.lease
        and self.lease.sent
        and not self.lease.started
        and not self.branch_cancelled
        and G.GetTime() > self.lease.response_deadline
    then
        self:CancelBranch("native-deer-response-deadline")
    end
    if self.fire_done and self:CountAttacks() == 0 and not magic(self.deer) then
        self:Recover("complete")
    end
end
function C:Recover(reason)
    if not self.active or self.recovering then
        return
    end
    if self:CountAttacks() > 0 then
        self:After(0.7, function()
            self:Recover(reason)
        end)
        return
    end
    self.recovering = true
    self.phase = "recovery"
    self.end_reason = reason
    if self.lease then
        self.lease.revoked = true
    end
    self.inst.SoundEmitter:KillSound("asc_kl_fire")
    self.inst.sg:GoToState("asc_kl_recover", self)
    self:Trace("recovery-begin", { seconds = 2.5, reason = reason, attacks = self:CountAttacks() })
end
function C:CleanObjects()
    for _, e in ipairs(self.objects) do
        if valid(e) then
            e._asc_kl_closed = true
            e:Remove()
        end
    end
    self.objects = {}
    self.fronts = {}
end
function C:ReleaseTasks()
    for _, r in ipairs(self.tasks) do
        if r.task then
            r.task:Cancel()
            r.task = nil
        end
    end
    self.tasks = {}
end
function C:Finish()
    if not self.active then
        return
    end
    self:ReleaseTasks()
    self:CleanObjects()
    self.active = false
    self.next_at = G.GetTime() + 6
    self.phase = "native"
    self.inst.sg:GoToState("idle")
    self:Trace("native-return", {
        reason = "complete",
        state = self.inst.sg.currentstate.name,
        brain_running = self.inst.brain and not self.inst.brain.stopped or false,
        attackable = not self.inst.components.health.invincible,
        attacks = self:CountAttacks(),
        resources = self:CountResources(),
    })
    self:Trace("end", { reason = "complete", branch_result = self.end_reason, emitted = self.emitted or 0 })
end
function C:Abort(reason, go_idle)
    if self.lease then
        self.lease.revoked = true
    end
    self:ReleaseTasks()
    self:CleanObjects()
    self.inst.SoundEmitter:KillSound("asc_kl_fire")
    local was = self.active
    self.active = false
    self.next_at = G.GetTime() + 6
    if go_idle and alive(self.inst) and self.inst.sg.currentstate.name:sub(1, 7) == "asc_kl_" then
        self.inst.sg:GoToState("idle")
    end
    if was then
        self:Trace("abort", { reason = reason, resources = 0, attacks = 0 })
    end
end
function C:Try()
    if self.active then
        return true
    end
    local e = self.inst
    local target = e.components.combat.target
    if
        not alive(e)
        or not alive(target)
        or G.GetTime() < self.next_at
        or e.sg:HasStateTag("busy")
        or e.sg.mem.wantstotransition
        or e.sg.mem.sleeping
        or not self:FindRed()
    then
        return false
    end
    if e._asc_kl_chain ~= "C1" then
        return false
    end
    self.active = true
    self.recovering = false
    self.phase = "M1"
    self.chain = "C1"
    self.cast = self.cast + 1
    self.target = target
    self.anchor = nil
    self.lease = nil
    self.deer = nil
    self.line = nil
    self.branch_cancelled = false
    self.fire_done = false
    self.emitted = 0
    self.hits = {}
    local x, z = pos(target)
    e:ForceFacePoint(x, 0, z)
    self.angle = e.Transform:GetRotation()
    self:Trace(
        "begin",
        { target = target.GUID, unchained = e:IsUnchained(), enraged = e.enraged or false, root = "natural-doattack" }
    )
    e.sg:GoToState("asc_kl_claw", self)
    return true
end
function M.attach_deer(inst)
    if inst._asc_kl_native_DoCast then
        return
    end
    local original = inst.DoCast
    inst._asc_kl_native_DoCast = original
    inst.DoCast = function(e, targets)
        local lease = e._asc_kl_lease
        if lease then
            return lease.controller:NativeDoCast(e, lease)
        end
        return original(e, targets)
    end
    inst:ListenForEvent("newstate", function(e)
        local lease = e._asc_kl_lease
        if not lease then
            return
        end
        if magic(e) then
            if not lease.started then
                lease.started = true
                lease.controller:Trace("deer-response-started", { deer = e.GUID, state = e.sg.currentstate.name })
            end
        elseif lease.started then
            e._asc_kl_lease = nil
            if
                lease.controller.active
                and lease.controller.lease == lease
                and lease.controller.cast == lease.cast
                and not lease.triggered
            then
                lease.controller:CancelBranch("deer-cast-interrupted")
            end
        end
    end)
end
function M.attach(inst, chain)
    local c = setmetatable(
        { inst = inst, cast = 0, objects = {}, tasks = {}, fronts = {}, hits = {}, history = {}, next_at = 0 },
        C
    )
    inst._asc_kl = c
    inst._asc_kl_chain = chain
    inst:ListenForEvent("newstate", function(e)
        if c.active and e.sg.currentstate.name:sub(1, 7) ~= "asc_kl_" then
            c:Abort("native-state-" .. e.sg.currentstate.name)
        end
    end)
    inst:ListenForEvent("death", function()
        c:Abort("death")
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-removed")
    end)
    inst:ListenForEvent("entitysleep", function()
        c:Abort("owner-sleep")
    end)
    inst:DoPeriodicTask(0.1, function()
        if c.active and (not alive(inst) or not alive(c.target)) then
            c:Abort("target-or-owner-lost", true)
        end
    end)
end
function M.install(api)
    local State, EventHandler, TimeEvent = api.State, api.EventHandler, api.TimeEvent
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_claw",
            tags = { "busy", "attack" },
            onenter = function(e, c)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_claws")
                e.components.combat:StartAttack()
                if c.Warn then
                    c:Warn("M1")
                end
            end,
            timeline = {
                TimeEvent(12 * G.FRAMES, function(e)
                    e._asc_kl:Claw(1, 1)
                end),
                TimeEvent(16 * G.FRAMES, function(e)
                    local c = e._asc_kl
                    if alive(c.target) then
                        local x, z = pos(c.target)
                        e:ForceFacePoint(x, 0, z)
                        c.angle = e.Transform:GetRotation()
                    end
                    c:Trace("M1-second-lock", { angle = c.angle })
                    if c.Warn then
                        c:Warn("M1-2")
                    end
                end),
                TimeEvent(21 * G.FRAMES, function(e)
                    e._asc_kl:Claw(-1, 2)
                end),
            },
            events = {
                EventHandler("animover", function(e)
                    if e.AnimState:AnimDone() then
                        e._asc_kl:Command()
                    end
                end),
            },
        })
    )
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_command",
            tags = { "busy" },
            onenter = function(e, c)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_command_pre")
                e:DoFoleySounds(0.7)
                e.sg:SetTimeout(c.command_kind == "M2" and 13 or 9)
            end,
            timeline = {
                TimeEvent(3 * G.FRAMES, function(e)
                    e.AnimState:PlayAnimation("asc_kl_command_loop", true)
                    e._asc_kl:SendCommand()
                end),
            },
            onupdate = function(e)
                e._asc_kl:PollCommand()
            end,
            ontimeout = function(e)
                e._asc_kl:CancelBranch("command-deadline")
                e._asc_kl:Recover("command-deadline")
            end,
        })
    )
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_recover",
            tags = { "busy" },
            onenter = function(e, c)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_command_pst")
                e.AnimState:PushAnimation("idle_loop", true)
                e.sg:SetTimeout(2.5)
            end,
            ontimeout = function(e)
                e._asc_kl:Finish()
            end,
        })
    )
    api.AddStategraphPostInit("klaus", function(sg)
        for _, name in ipairs({ "doattack", "chomp" }) do
            local old = sg.events[name]
            sg.events[name] = EventHandler(name, function(e, data)
                if e._asc_kl and e._asc_kl:Try() then
                    return
                end
                if old then
                    old.fn(e, data)
                end
            end)
        end
        for _, name in ipairs({ "enrage", "transition" }) do
            local old = sg.events[name]
            sg.events[name] = EventHandler(name, function(e, data)
                if e._asc_kl and e._asc_kl.active then
                    e._asc_kl:Abort("native-" .. name, true)
                end
                if old then
                    old.fn(e, data)
                end
            end)
        end
    end)
end
M.C = C
return M
