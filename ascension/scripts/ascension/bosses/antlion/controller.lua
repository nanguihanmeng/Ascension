-- Stationary ordinary chains; only implemented explicitly selected roots execute.
local G = rawget(_G, "GLOBAL") or _G
local c2 = require("ascension.bosses.antlion.c2")
local c3 = require("ascension.bosses.antlion.c3")
local M = {}
local C = {}
C.__index = C
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead()
end
local function point(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return x, z
end
local function distance(ax, az, bx, bz)
    return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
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
    if #self.history > 160 then
        table.remove(self.history, 1)
    end
    print("[ASC_AL] " .. G.json.encode(row))
end
function C:At(u, v)
    return self.x + self.ux * u - self.uz * v, self.z + self.uz * u + self.ux * v
end
function C:Source(e)
    return alive(e)
        and not e._asc_al_closed
        and e._asc_al_ready
        and e._asc_al_owner == self.inst
        and e._asc_al_cast == self.cast
end
function C:Count()
    local n = 0
    for _, e in ipairs(self.objects) do
        if valid(e) then
            n = n + 1
        end
    end
    return n
end
function C:FX(kind, x, z)
    if self:Count() >= (self.chain == "C2" and 64 or 40) then
        self:Trace("resource-limit")
        return
    end
    local e = G.SpawnPrefab("asc_al_" .. kind)
    if not e then
        self:Trace("spawn-failed", { kind = kind })
        return
    end
    e.Transform:SetPosition(x, 0, z)
    e._asc_al_owner = self.inst
    e._asc_al_cast = self.cast
    self.objects[#self.objects + 1] = e
    return e
end
function C:After(delay, fn, source, issued)
    local record = { issued = issued }
    self.tasks[#self.tasks + 1] = record
    record.task = self.inst:DoTaskInTime(delay, function()
        record.task = nil
        if not alive(self.inst) then
            return
        end
        if not issued and (not self.active or not alive(self.target) or (source and not self:Source(source))) then
            self:Trace("unissued-cancelled", { source = source and source.GUID or false })
            return
        end
        fn()
    end)
end
function C:Ground(x, z, r, occupied, ignore_mobile)
    for _, d in ipairs({ { 0, 0 }, { r, 0 }, { -r, 0 }, { 0, r }, { 0, -r } }) do
        if
            not G.TheWorld.Map:IsPassableAtPoint(x + d[1], 0, z + d[2])
            or G.TheWorld.Map:IsPointNearHole(G.Vector3(x + d[1], 0, z + d[2]))
        then
            return false
        end
    end
    for _, e in ipairs(G.TheSim:FindEntities(x, 0, z, r + 3, nil, { "INLIMBO", "FX", "playerghost" })) do
        if e ~= self.inst and e._asc_al_owner ~= self.inst and not (ignore_mobile and e.components.locomotor) then
            local ex, ez = point(e)
            local er = e:GetPhysicsRadius(0)
            if occupied and e:HasTag("player") and distance(x, z, ex, ez) < r + er + 0.25 then
                return false
            end
            if e.Physics and e.Physics:IsActive() and er > 0.1 then
                local mask = e.Physics:GetCollisionMask()
                if G.checkbit(mask, G.COLLISION.CHARACTERS) and distance(x, z, ex, ez) < r + er then
                    return false
                end
            end
        end
    end
    return true
end
function C:Route(v)
    for u = 1.8, 7.8, 0.3 do
        local x, z = self:At(u, v)
        if not self:Ground(x, z, 0.55, false) then
            return false
        end
        for _, wall in ipairs(self.banks) do
            if self:Source(wall) then
                local wx, wz = point(wall)
                if distance(x, z, wx, wz) < 1.27 then
                    return false
                end
            end
        end
    end
    return true
end
function C:Damage(x, z, r, raw, token, ax, az)
    if not alive(self.inst) or not self.inst.components.combat then
        return
    end
    local seen = self.hits[token] or {}
    self.hits[token] = seen
    ax, az = ax or x, az or z
    for _, e in
        ipairs(
            G.TheSim:FindEntities(
                (x + ax) / 2,
                0,
                (z + az) / 2,
                r + 3 + distance(x, z, ax, az) / 2,
                { "_combat" },
                { "INLIMBO", "FX", "playerghost", "asc_al_resource" }
            )
        )
    do
        if
            alive(e)
            and e ~= self.inst
            and e._asc_al_owner ~= self.inst
            and e.components.combat
            and not seen[e.GUID]
            and self.inst.components.combat:CanTarget(e)
        then
            local ex, ez = point(e)
            local dx, dz = x - ax, z - az
            local square = dx * dx + dz * dz
            local t = square > 0 and math.max(0, math.min(1, ((ex - ax) * dx + (ez - az) * dz) / square)) or 0
            if distance(ax + dx * t, az + dz * t, ex, ez) <= r + e:GetPhysicsRadius(0) then
                seen[e.GUID] = true
                local c = self.inst.components.combat
                local old, range = c.defaultdamage, c.ignorehitrange
                local before = e.components.health.currenthealth
                c:SetDefaultDamage(raw)
                c.ignorehitrange = true
                local ok, err = pcall(c.DoAttack, c, e)
                c:SetDefaultDamage(old)
                c.ignorehitrange = range
                self:Trace("damage", {
                    target = e.GUID,
                    token = token,
                    physical = raw,
                    radius = r,
                    x = x,
                    z = z,
                    from_x = ax,
                    from_z = az,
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
end
function C:Wave(source, u, v, end_u, end_v, token, raw, options)
    if not self:Source(source) then
        return
    end
    options = options or {}
    local x, z = self:At(u, v)
    local e = self:FX(options.fx or "ridge", x, z)
    if not e then
        return
    end
    if options.warning then
        e.AnimState:PlayAnimation((e._asc_al_anim_prefix or "med") .. "_pre", true)
    end
    e._asc_al_source = source
    if options.visual_update then
        options.visual_update(e, 0)
    end
    local endx, endz = self:At(end_u, end_v)
    self:Trace(
        "ridge-warning",
        { source = source.GUID, entity = e.GUID, x = x, z = z, end_x = endx, end_z = endz, token = token }
    )
    self:After(options.warning or 28 * G.FRAMES, function()
        if not valid(e) then
            return
        end
        e._asc_al_issued = true
        e.AnimState:SetLayer(G.LAYER_WORLD)
        e.AnimState:SetSortOrder(0)
        e.AnimState:PlayAnimation((e._asc_al_anim_prefix or "med") .. "_pst")
        e.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/break")
        local started = G.GetTime()
        local lastx, lastz = x, z
        local movement
        local duration = options.duration or 0.75
        if options.move_source and self:Source(source) then
            source.AnimState:OverrideSymbol("cracks1", "antlion_sinkhole", "cracks_pre2")
        end
        self:Trace(
            "ridge-launch",
            { source = source.GUID, entity = e.GUID, x = x, z = z, end_x = endx, end_z = endz, token = token }
        )
        movement = e:DoPeriodicTask(G.FRAMES, function()
            if not alive(self.inst) then
                movement:Cancel()
                e:Remove()
                return
            end
            local t = math.min(1, (G.GetTime() - started) / duration)
            local nx, nz = x + (endx - x) * t, z + (endz - z) * t
            e.Transform:SetPosition(nx, 0, nz)
            if options.move_source and self:Source(source) then
                source.Transform:SetPosition(nx, 0, nz)
            end
            local radius = options.radius_fn and options.radius_fn(t) or options.radius or 0.72
            if options.visual_update then
                options.visual_update(e, t)
            end
            self:Damage(nx, nz, radius, raw, token, lastx, lastz)
            lastx, lastz = nx, nz
            if t >= 1 then
                movement:Cancel()
                e._asc_al_wave_done = true
                self:Trace("ridge-arrived", { source = source.GUID, entity = e.GUID, x = nx, z = nz, token = token })
                if options.arrival then
                    options.arrival(e)
                end
                e:Break()
            end
        end)
    end, source)
    return e
end
function C:SourceBroken(source)
    self:Trace("source-broken", { source = source.GUID, unissued_only = true })
    for _, e in ipairs(self.objects) do
        if valid(e) and e._asc_al_source == source and not e._asc_al_issued then
            e:Break()
        end
    end
end
function C:Body(animation, loop)
    self.inst.AnimState:PlayAnimation(animation, loop or false)
    self:Trace("body", { animation = animation, rotation = self.inst.Transform:GetRotation() })
end
function C:Recovery(reason)
    if not self.active or self.phase == "recovery" or self.phase == "quiet" then
        return
    end
    self.phase = "recovery"
    self.phase_at = G.GetTime()
    for _, e in ipairs(self.banks) do
        if valid(e) then
            e:Close()
        end
    end
    for _, e in ipairs(self.objects) do
        if valid(e) and e._asc_al_source and not e._asc_al_issued then
            e:Break()
        end
    end
    self:Body("cast_pst")
    self:Trace("recovery-begin", { reason = reason, seconds = 3.6 })
end
function C:Commit()
    if #self.banks ~= 3 then
        self:Trace("edge-rejected", { reason = "incomplete-bank-group" })
        self:Recovery("incomplete-bank-group")
        return
    end
    if not (self:Route(-2) and self:Route(2)) then
        self:Trace("edge-rejected", { reason = "two-real-routes-unavailable" })
        self:Recovery("no-two-routes")
        return
    end
    local tx, tz = point(self.target)
    local lateral = -(tx - self.x) * self.uz + (tz - self.z) * self.ux
    local side = lateral > 0 and 1 or -1
    local left = side == 1 and self.banks[2] or self.banks[1]
    local right = side == 1 and self.banks[3] or self.banks[2]
    if not (self:Source(left) and self:Source(right)) then
        self:Trace("edge-rejected", { reason = "missing-real-adjacent-sources" })
        self:Recovery("broken-before-edge")
        return
    end
    self.phase = "M1"
    self.phase_at = G.GetTime()
    self.side = side
    self.sources = { left, right }
    self:Body("cast_pre")
    self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/cast_pre")
    self:Trace("E01", {
        sources = { left.GUID, right.GUID },
        side = side,
        gate_v = side * 2,
        locked = true,
        route_negative = true,
        route_positive = true,
    })
    -- Two actual moving heads converge from their retained source footprints.
    -- Their swept damage follows the rendered head, and the tail is clean.
    for index, source in ipairs(self.sources) do
        local startv = source._asc_al_v
        self:Wave(source, 3.8, startv, 3.8, side * 2, "M1-pinch-" .. index, 80)
        self:After(2, function()
            self:LaunchFall(source, index, side)
        end, source)
    end
end
function C:LaunchFall(source, index, side)
    if not self:Source(source) then
        return
    end
    local u = 3.8 + (index - 1) * 1.5
    local x, z = self:At(u, side * 2)
    local e = self:FX("fall", x, z)
    if not e then
        return
    end
    e._asc_al_issued = true
    e.Transform:SetPosition(x, 0, z)
    self:Trace("fall-issued", { source = source.GUID, entity = e.GUID, x = x, z = z, token = "M1-fall-" .. index })
    -- Native idle_raised binds the fixed warning point; one authored 20-frame fall.
    self:After(0.4, function()
        if valid(e) then
            e.AnimState:PlayAnimation("fall")
        end
    end, nil, true)
    self:After(0.4 + 23 * G.FRAMES, function()
        if not valid(e) then
            return
        end
        e.AnimState:PlayAnimation("idle", true)
        e.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/sfx/break_spike")
        self:Damage(x, z, 1.05, 100, "M1-fall-" .. index)
        self:Trace("fall-impact", { source = source.GUID, entity = e.GUID, x = x, z = z })
        self:FX("dust", x, z)
        self:After(0.7, function()
            if valid(e) then
                e:Remove()
            end
        end, nil, true)
    end, nil, true)
end
function C:TryChain(target, selected)
    local i = self.inst
    if selected == "C2" then
        return c2.try(self, target)
    end
    if selected == "C3" then
        return c3.try(self, target)
    end
    if
        self.active
        or G.GetTime() < self.ready
        or selected ~= "C1"
        or not alive(i)
        or not i.components.combat
        or not i.sg
        or i.sg.sg.name ~= "antlion_angry"
        or i.sg:HasStateTag("busy")
        or i:IsAsleep()
        or not alive(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or not i.components.combat:CanTarget(target)
    then
        return false
    end
    local x, z = point(i)
    local tx, tz = point(target)
    local d = distance(x, z, tx, tz)
    if d < 4.5 or d > 9 then
        return false
    end
    self.x, self.z, self.ux, self.uz = x, z, (tx - x) / d, (tz - z) / d
    self.banks = {}
    self.objects = {}
    self.tasks = {}
    self.hits = {}
    self.loop = false
    for _, v in ipairs({ -4, 0, 4 }) do
        local wx, wz = self:At(3.8, v)
        if not self:Ground(wx, wz, 0.72, true) then
            self:Trace("root-rejected", { reason = "bank-footprint-occupied", x = wx, z = wz })
            return false
        end
    end
    self.cast = self.cast + 1
    self.chain = "C1"
    self.target = target
    self.active = true
    self.phase = "M2"
    self.phase_at = G.GetTime()
    self.brain_owned = i.brain and not i.brain.stopped
    if self.brain_owned then
        i.brain:Stop("asc_al")
    end
    i:ClearBufferedAction()
    i.Physics:Stop()
    i:ForceFacePoint(tx, 0, tz)
    i.sg:GoToState("asc_al_cast")
    i.components.combat:StartAttack()
    self:Body("cast_sandcastle")
    self:Trace("begin", {
        target = target.GUID,
        origin = { x = x, z = z },
        axis = { x = self.ux, z = self.uz },
        natural = "native-doattack",
        distance = d,
    })
    for _, v in ipairs({ -4, 0, 4 }) do
        local wx, wz = self:At(3.8, v)
        local e = self:FX("bank", wx, wz)
        if e then
            e._asc_al_can_activate = function(w)
                local wx, wz = point(w)
                local ok = self:Ground(wx, wz, 0.72, true)
                if not ok then
                    self:Trace("bank-cancelled", { entity = w.GUID, reason = "occupied-at-actual-collision-enable" })
                end
                return ok
            end
            e._asc_al_activated = function(w)
                local wx, wz = point(w)
                self:Trace(
                    "bank-active",
                    { entity = w.GUID, x = wx, z = wz, radius = w:GetPhysicsRadius(0), actual_collision = true }
                )
            end
            e._asc_al_v = v
            e._asc_al_broken = function(w)
                self:SourceBroken(w)
            end
            self.banks[#self.banks + 1] = e
        end
    end
    self:After(1.2, function()
        for index, e in ipairs(self.banks) do
            local wx, wz = point(e)
            if self:Ground(wx, wz, 0.72, true) then
                e:Raise()
                self:Trace("bank-rise-begin", { entity = e.GUID, x = wx, z = wz, radius = 0.72 })
                self:After(0.1, function()
                    self:Wave(e, 5.4, e._asc_al_v, 6.6, e._asc_al_v, "M2-push-" .. index, 80)
                end, e)
            else
                e:Close()
                self:Trace("bank-cancelled", { entity = e.GUID, reason = "occupied-at-rise" })
            end
        end
    end)
    return true
end
function C:Try(target)
    if self:Count() > 0 then
        return false
    end
    -- Short chains still observe the minimum interval between roots.
    local selected = ({ "C1", "C2", "C3" })[self.next_chain or 1]
    local started = G.GetTime()
    if not self:TryChain(target, selected) then
        return false
    end
    self.normal_ready = started + 12
    self:Trace("normal-selected", {
        selected = selected,
        earliest_next = self.normal_ready,
        clock = "minimum-root-interval; complete-recovery-and-quiet-also-required",
    })
    return true
end
function C:End(reason)
    if not self.active then
        return
    end
    self.active = false
    if reason == "complete" then
        self.ready = math.max(G.GetTime(), self.normal_ready or 0)
        self.next_chain = (self.next_chain or 1) % 3 + 1
    else
        self.ready = G.GetTime() + 12
    end
    self:Trace("end", { reason = reason, ready = self.ready })
    if self.brain_owned and self.inst.brain then
        self.inst.brain:Start("asc_al")
    end
    self.brain_owned = false
    if not self.leaving and self.inst.sg and self.inst.sg:HasStateTag("asc_al_owned") then
        self.inst.sg:GoToState("idle")
    end
    self:Trace("native-return", {
        reason = reason,
        active = self.active,
        brain_running = self.inst.brain and not self.inst.brain.stopped or false,
        state = self.inst.sg and self.inst.sg.currentstate.name or false,
    })
end
function C:Abort(reason, all)
    for _, t in ipairs(self.tasks) do
        if t.task and (all or not t.issued) then
            t.task:Cancel()
            t.task = nil
        end
    end
    for _, e in ipairs(self.objects) do
        if valid(e) and (all or not e._asc_al_issued) then
            if all then
                e:Remove()
            elseif e.Close then
                e:Close()
            elseif e.Break then
                e:Break()
            else
                e:Remove()
            end
        end
    end
    if self.active then
        self:Trace("abort", { reason = reason, all = all or false })
        self:End(reason)
    end
end
function C:Update()
    if not self.active then
        return
    end
    if not alive(self.inst) then
        self:Abort("owner-death", true)
        return
    end
    if
        not alive(self.target)
        or not self.inst.components.combat
        or self.inst.components.combat.target ~= self.target
    then
        self:Abort("original-target-invalid", false)
        return
    end
    local t = G.GetTime() - self.phase_at
    if self.chain == "C2" and c2.update(self) then
        return
    end
    if self.chain == "C3" and c3.update(self) then
        return
    end
    if self.phase == "M2" and t >= 2.6 then
        self:Commit()
    elseif self.phase == "M1" then
        if t >= 1.233 and not self.loop then
            self.loop = true
            self:Body("cast_loop_active")
        end
        if t >= 3.7 then
            self:Recovery("last-landing-complete")
        end
    elseif self.phase == "recovery" and t >= 3.6 then
        self.phase = "quiet"
        self.phase_at = G.GetTime()
        self:Body("idle", true)
        self:Trace("quiet-begin", { seconds = 1 })
    elseif self.phase == "quiet" and t >= 1 and G.GetTime() >= (self.normal_ready or 0) then
        self:End("complete")
    end
end
function M.attach(inst)
    local c = setmetatable(
        { inst = inst, cast = 0, ready = 0, active = false, history = {}, objects = {}, tasks = {}, banks = {} },
        C
    )
    inst._asc_al = c
    inst:ListenForEvent("death", function()
        c:Abort("owner-death", true)
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove", true)
        for _, e in ipairs(c.objects) do
            if valid(e) then
                e:Remove()
            end
        end
    end)
    return c
end
function M.install(api)
    api.AddStategraphPostInit("antlion_angry", function(sg)
        local old = assert(sg.events.doattack).fn
        sg.events.doattack.fn = function(inst, data, ...)
            local c = inst._asc_al
            if c and (c.active or c:Try(data and data.target or inst.components.combat.target)) then
                return true
            end
            return old(inst, data, ...)
        end
    end)
    api.AddStategraphState(
        "antlion_angry",
        api.State({
            name = "asc_al_cast",
            tags = { "busy", "attack", "asc_al_owned" },
            onenter = function(inst)
                inst.Physics:Stop()
            end,
            onupdate = function(inst)
                if inst._asc_al then
                    inst._asc_al:Update()
                end
            end,
            onexit = function(inst, nextstate)
                local c = inst._asc_al
                if c and c.active then
                    c.leaving = true
                    c:Abort("native-state-" .. tostring(nextstate), false)
                    c.leaving = false
                end
            end,
            events = {
                api.EventHandler("doattack", function()
                    return true
                end),
                api.EventHandler("animover", function()
                    return true
                end),
                api.EventHandler("attacked", function(inst, data)
                    if G.CommonHandlers then
                        G.CommonHandlers.TryElectrocuteOnAttacked(inst, data)
                    end
                    return true
                end),
            },
        })
    )
end
M.Controller = C
return M
