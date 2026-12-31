local G = rawget(_G, "GLOBAL") or _G
local deer_cast_adapter = require("ascension.bosses.klaus.deer_cast_adapter")
local M = {}

local function alive(entity)
    return entity and entity:IsValid() and entity.components.health and not entity.components.health:IsDead()
end
local function pos(entity)
    local x, _, z = entity.Transform:GetWorldPosition()
    return x, z
end
local function ground(x, z)
    return G.TheWorld.Map:IsPassableAtPoint(x, 0, z) and not G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z))
end
local function clearleg(x, z, axis, length)
    for i = 0, length do
        local px, pz = x + i * axis.x, z + i * axis.z
        for side = -1, 1 do
            if not ground(px - side * axis.z, pz + side * axis.x) then
                return false
            end
        end
        for _, e in ipairs(G.TheSim:FindEntities(px, 0, pz, 4, { "blocker" }, { "INLIMBO" })) do
            local ex, ez = pos(e)
            if (ex - px) ^ 2 + (ez - pz) ^ 2 < (1 + e:GetPhysicsRadius(0.5)) ^ 2 then
                return false
            end
        end
    end
    return true
end
local ELBOW, WIDTH, CELL = 4, 2.2, 4
local function route(x, z)
    local d = math.sqrt(0.5)
    for _, a in ipairs({ { x = d, z = -d }, { x = -d, z = d }, { x = d, z = d }, { x = -d, z = -d } }) do
        local ex, ez = x + ELBOW * a.x, z + ELBOW * a.z
        if clearleg(x, z, a, 14) then
            for _, b in ipairs({ { x = -a.z, z = a.x }, { x = a.z, z = -a.x } }) do
                if clearleg(ex, ez, b, 31) then
                    return {
                        x = x,
                        z = z,
                        axis = a,
                        turn = b,
                        ex = ex,
                        ez = ez,
                        exit_x = ex + 31 * b.x,
                        exit_z = ez + 31 * b.z,
                    }
                end
            end
        end
    end
end
local function inleg(dx, dz, a, first, last, radius)
    local along = dx * a.x + dz * a.z
    return along + radius >= first and along - radius <= last and math.abs(dx * a.z - dz * a.x) <= WIDTH + radius
end
local function safe(r, shifted, x, z, radius)
    return inleg(x - r.x, z - r.z, r.axis, shifted and 3.1 or 1.4, shifted and ELBOW or 14, radius)
        or shifted and inleg(x - r.ex, z - r.ez, r.turn, 0, 31, radius)
end
local function source(c, gem)
    local r = c.m7_sources[gem]
    return r and c:Source(r.anchor) and r or nil
end
local function colour(e, red, alpha)
    if red then
        e.AnimState:SetMultColour(1, 0.8, 0.55, alpha)
    else
        e.AnimState:SetMultColour(0.65, 0.9, 1, alpha)
    end
end

function M.attach(controller)
    local release = controller.ReleaseOrdinary
    local poll = controller.PollCommand
    local front = controller.Front
    local try, finish, abort = controller.Try, controller.Finish, controller.Abort

    function controller:StartM7(target, scope)
        local boss = self.inst
        if
            self.active
            or not alive(boss)
            or not alive(target)
            or self:CountResources() ~= 0
            or boss.sg:HasStateTag("busy")
            or boss.sg.mem.wantstotransition
            or boss.sg.mem.sleeping
        then
            return false
        end
        local red, blue = self:FindDeer("red"), self:FindDeer("blue")
        if not red or not blue then
            return false
        end
        local x, z = pos(target)
        local r = route(x, z)
        if not r then
            return false
        end
        self.active, self.recovering = true, false
        self.cast, self.chain, self.target = self.cast + 1, "M7", target
        self.m7_full, self.m7_route, self.m7_sources = true, r, {}
        self.m7_progress = nil
        self.anchor, self.lease, self.deer, self.intersection, self.empty = nil, nil, nil, nil, nil
        self.branch_cancelled, self.fire_done, self.emitted, self.planned_fronts = false, false, 0, 0
        self.hits, self.warnings = {}, {}
        boss:ForceFacePoint(x, 0, z)
        self.angle = boss.Transform:GetRotation()
        red.components.combat:SetTarget(nil)
        blue.components.combat:SetTarget(nil)
        self:Trace("m7-begin", {
            scope = scope,
            target = target.GUID,
            red = red.GUID,
            blue = blue.GUID,
            origin_x = x,
            origin_z = z,
            exit_x = r.exit_x,
            exit_z = r.exit_z,
        })
        self:M7Stage(1, "drop")
        self:Trace("m7-route", { stage = 1, axis = r.axis, turn = r.turn, elbow = ELBOW, width = WIDTH })
        self:Warn("M7-drop-red")
        boss.sg:GoToState("asc_kl_m7_drop")
        return true
    end

    function controller:M7Stage(stage, name)
        self.m7_stage, self.phase = stage, "M7-" .. name
        self:Trace("m7-stage", { stage = stage, name = name })
    end

    function controller:M7Drop(gem)
        local r = self.m7_route
        local x, z = self:At(3.3, gem == "red" and -1.2 or 1.2)
        local a = self.angle * G.DEGREES
        local ux, uz = math.cos(a), -math.sin(a)
        local vx, vz = ux, uz
        if gem == "blue" then
            vx, vz = 0.6 * ux - 0.8 * uz, 0.6 * uz + 0.8 * ux
        end
        local record = self:NewLine(x, z, r.x + 6 * vx, r.z + 6 * vz, gem == "red" and "m7-red" or "cold")
        if not record then
            self:Trace("m7-side-skipped", { gem = gem, reason = "illegal-ground" })
            return
        end
        self.m7_sources[gem] = record
        local red = gem == "red"
        record.anchor.Transform:SetScale(1.8, 1.8, 1.8)
        colour(record.anchor, red, 1)
        local token, raw, radius = "M7-drop-" .. gem, 24, 3.6
        self:Impact(token)
        local fx = self:Spawn("asc_kl_impact", x, z)
        if fx then
            fx.Transform:SetScale(3.8, 3.8, 3.8)
            colour(fx, red, 0.85)
        end
        local burst = self:Spawn(red and "asc_kl_firebreak" or "asc_kl_icebreak", x, z)
        if burst then
            burst.Transform:SetScale(1.2, 0.65, 1.2)
            burst.AnimState:SetMultColour(1, 1, 1, 0.55)
        end
        self:Trace("m7-danger", {
            stage = 1,
            token = token,
            raw = raw,
            until_at = G.GetTime(),
            cells = { { x = x, z = z, source = record.anchor.GUID } },
            half_extent = radius,
            shape = "disc",
        })
        self:Damage(self.inst, function(e)
            local ex, ez = pos(e)
            local size = e:GetPhysicsRadius(0)
            return (ex - x) ^ 2 + (ez - z) ^ 2 <= (radius + size) ^ 2 and not safe(r, false, ex, ez, size)
        end, token, raw, { x = x, z = z, radius = radius + 2 })
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/step")
        G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.28, 0.025, 0.18, self.inst, 25)
    end

    function controller:M7Deer(gem)
        local r = source(self, gem)
        if not r or not self:FindDeer(gem) then
            self:Trace("m7-side-skipped", { gem = gem, reason = "source-or-deer-unavailable" })
            if gem == "red" then
                self:M7Deer("blue")
            else
                self:M7Shift()
            end
            return
        end
        self.anchor = r.anchor
        self:Issue("M7-" .. gem, gem, r, r.line)
    end

    function controller:M7Shift()
        if not source(self, "red") and not source(self, "blue") then
            self:Recover("m7-all-locks-broken")
            return
        end
        self:M7Stage(3, "shift")
        local r = self.m7_route
        self.inst:ForceFacePoint(r.x + 8 * r.axis.x, 0, r.z + 8 * r.axis.z)
        self.inst.sg:GoToState("asc_kl_m7_haul")
        self:Trace("m7-route", { stage = 3, axis = r.axis, turn = r.turn, elbow = ELBOW, width = WIDTH })
        self:PrepareM7Tiles(2, 2)
        self:M7Pulse("M7-shift", 64)
        self:After(1.3, function()
            for _, cell in ipairs(self.m7_tiles) do
                if cell.fx:IsValid() then
                    cell.fx:Remove()
                end
            end
            if not source(self, "red") and not source(self, "blue") then
                self:Recover("m7-all-locks-broken")
                return
            end
            self:M7Stage(4, "fall")
            self:PrepareM7Tiles(5, 4)
            for i = 1, 6 do
                local token = "M7-fall-" .. i
                self:After((i - 1) * 0.97, function()
                    self:M7Pulse(token, 3000)
                end)
            end
            self:After(6.1, function()
                self:Recover("complete")
            end)
        end)
    end

    function controller:PrepareM7Tiles(nx, nz)
        local r = self.m7_route
        self.m7_tiles = {}
        for i = -nx, nx do
            for j = -nz, nz do
                local x, z = r.x + i * CELL, r.z + j * CELL
                local ok = not safe(r, true, x, z, 1.5) and ground(x, z)
                for _, dx in ipairs({ -1.95, 1.95 }) do
                    for _, dz in ipairs({ -1.95, 1.95 }) do
                        ok = ok and ground(x + dx, z + dz)
                    end
                end
                if ok then
                    local gem = i < 0 or i == 0 and j < 0
                    local e = self:Spawn(gem and "asc_kl_fall" or "asc_kl_frost", x, z)
                    if e then
                        colour(e, gem, 0)
                        self.m7_tiles[#self.m7_tiles + 1] =
                            { x = x, z = z, i = i, j = j, gem = gem and "red" or "blue", fx = e }
                    end
                end
            end
        end
    end

    function controller:M7Pulse(token, raw)
        local function paint(alpha)
            local red, blue = source(self, "red"), source(self, "blue")
            local cells, first = {}, nil
            for _, cell in ipairs(self.m7_tiles) do
                local warm = cell.gem == "red"
                local r = warm and red or not warm and blue
                if cell.fx:IsValid() then
                    colour(cell.fx, warm, r and alpha or 0)
                    if r then
                        first = first or cell.fx
                        cells[#cells + 1] =
                            { x = cell.x, z = cell.z, i = cell.i, j = cell.j, source = r.anchor.GUID, gem = cell.gem }
                    end
                end
            end
            return cells, first
        end
        if not source(self, "red") and not source(self, "blue") then
            self:Recover("m7-all-locks-broken")
            return
        end
        self:Warn(token)
        local falling = paint(0)
        for n = 1, #falling, math.max(1, math.floor(#falling / 6)) do
            local p = falling[n]
            local chain = self:Spawn("asc_kl_falling_chain", p.x, p.z)
            if chain then
                local x, z = pos(self.target)
                local scale = (p.x - x) ^ 2 + (p.z - z) ^ 2 < 20.25 and 1 or 2.2
                chain.Transform:SetScale(scale, scale, scale)
            end
        end
        self.inst:DoFoleySounds()
        self:After(0.4, function()
            local cells, fx = paint(0.9)
            if not fx then
                return
            end
            local stage = self.m7_stage
            local r = self.m7_route
            local until_at = G.GetTime() + 0.55
            self.fronts[#self.fronts + 1] = { fx = fx, until_at = until_at }
            self:Impact(token)
            local compact = {}
            for _, cell in ipairs(cells) do
                compact[#compact + 1] = { cell.i, cell.j, cell.source }
            end
            self:Trace("m7-danger", {
                stage = stage,
                token = token,
                raw = raw,
                until_at = until_at,
                cells = compact,
                grid = { x = r.x, z = r.z, step = CELL },
                half_extent = CELL / 2,
                shape = "tiles",
            })
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/step")
            G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.3, 0.025, stage == 4 and 0.24 or 0.14, self.inst, 34)
            for n = 1, #cells, math.max(1, math.floor(#cells / 8)) do
                local p = cells[n]
                local x, z = pos(self.target)
                if (p.x - x) ^ 2 + (p.z - z) ^ 2 >= 30.25 then
                    local burst = self:Spawn(p.gem == "red" and "asc_kl_firebreak" or "asc_kl_icebreak", p.x, p.z)
                    if burst then
                        burst.Transform:SetScale(1.3, 0.8, 1.3)
                        burst.AnimState:SetMultColour(1, 1, 1, 0.55)
                    end
                end
            end
            local function hit()
                self:Damage(self.inst, function(e)
                    local x, z = pos(e)
                    local size = e:GetPhysicsRadius(0)
                    if safe(r, true, x, z, size) then
                        return false
                    end
                    for _, p in ipairs(cells) do
                        if math.abs(x - p.x) <= CELL / 2 + size and math.abs(z - p.z) <= CELL / 2 + size then
                            return true
                        end
                    end
                    return false
                end, token, raw, { x = r.x, z = r.z, radius = 31 })
            end
            hit()
            for _, dt in ipairs({ 0.16, 0.32, 0.48 }) do
                self:After(dt, hit)
            end
            self:After(0.55, function()
                paint(0)
            end)
        end)
    end

    function controller:Try()
        local p = self.m7_progress
        local t = self.inst.components.combat.target
        if
            not self.active
            and self.inst._asc_kl_chain == "NORMAL"
            and p
            and p.C1
            and p.C2
            and p.target == t
            and G.GetTime() >= math.max(self.next_at, self.m7_next_at or 0)
            and self:StartM7(t, "NATURAL")
        then
            return true
        end
        return try(self)
    end

    function controller:Finish()
        if self.active and self.chain == "M7" and self.m7_full then
            self.m7_next_at = G.GetTime() + 36
        elseif self.active and self.inst._asc_kl_chain == "NORMAL" and (self.chain == "C1" or self.chain == "C2") then
            local p = self.m7_progress
            if not p or p.target ~= self.target then
                p = { target = self.target }
                self.m7_progress = p
            end
            p[self.chain] = true
        end
        finish(self)
    end

    function controller:Abort(reason, idle)
        local full = self.active and self.chain == "M7" and self.m7_full
        if
            full
            and reason:sub(1, 6) == "target"
            and alive(self.inst)
            and self.target:IsValid()
            and self.target.components.health:IsDead()
        then
            reason = "target_death"
        end
        abort(self, reason, idle)
        if full then
            self.m7_next_at = G.GetTime() + 36
            if idle and alive(self.inst) then
                self:Trace("native-return", {
                    reason = reason,
                    state = self.inst.sg.currentstate.name,
                    brain_running = self.inst.brain and not self.inst.brain.stopped or false,
                    attackable = not self.inst.components.health.invincible,
                    attacks = self:CountAttacks(),
                    resources = self:CountResources(),
                })
            end
        end
    end

    local recover = controller.Recover
    function controller:Recover(reason)
        if self.chain ~= "M7" or not self.m7_full then
            return recover(self, reason)
        end
        if not self.active or self.recovering then
            return
        end
        if self:CountAttacks() > 0 then
            self:After(0.6, function()
                self:Recover(reason)
            end)
            return
        end
        self:ReleaseTasks()
        self.recovering, self.phase, self.end_reason = true, "recovery", reason
        deer_cast_adapter.revoke(self.lease)
        self:CleanObjects()
        self.inst.SoundEmitter:KillSound("asc_kl_fire")
        self.inst.SoundEmitter:KillSound("asc_kl_ice")
        self.inst.sg:GoToState("asc_kl_m7_recover")
        self:Trace("recovery-begin", { seconds = 5, reason = reason, attacks = 0 })
    end

    function controller:StartM7Core(target)
        local boss = self.inst
        if
            self.active
            or not alive(boss)
            or not alive(target)
            or self:CountResources() ~= 0
            or boss.sg:HasStateTag("busy")
            or boss.sg.mem.wantstotransition
            or boss.sg.mem.sleeping
        then
            return false
        end
        local red, blue = self:FindDeer("red"), self:FindDeer("blue")
        if not red or not blue then
            return false
        end
        self.active = true
        self.recovering = false
        self.cast = self.cast + 1
        self.chain = "M7"
        self.phase = "M7-drop"
        self.target = target
        self.anchor, self.lease, self.deer = nil, nil, nil
        self.m7_source, self.m7_full = nil, false
        self.branch_cancelled, self.fire_done = false, false
        self.emitted, self.planned_fronts = 0, 8
        self.hits, self.warnings = {}, {}
        local x, _, z = target.Transform:GetWorldPosition()
        boss:ForceFacePoint(x, 0, z)
        self.angle = boss.Transform:GetRotation()
        local a = self.angle * G.DEGREES
        self.m7_far = { x = x + 6 * math.cos(a), z = z - 6 * math.sin(a) }
        red.components.combat:SetTarget(nil)
        blue.components.combat:SetTarget(nil)
        self:Trace(
            "m7-core-begin",
            { target = target.GUID, red = red.GUID, blue = blue.GUID, scope = "ENGINE_CORE_ENTRY" }
        )
        boss.sg:GoToState("asc_kl_m7_drop")
        return true
    end

    function controller:M7DropLock()
        local x, z = self:At(3.3, -1.2)
        local far = self.m7_far
        local source = self:NewLine(x, z, far.x, far.z, "m7-red")
        if not source then
            self:Abort("m7-core-route-blocked", true)
            return
        end
        self.m7_source, self.anchor = source, source.anchor
        source.anchor.Transform:SetScale(1.8, 1.8, 1.8)
        local impact = self:Spawn("asc_kl_impact", x, z)
        if impact then
            impact.Transform:SetScale(2.7, 2.7, 2.7)
        end
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/step")
        G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.35, 0.025, 0.2, self.inst, 25)
        self:Trace("m7-source-set", { source = source.anchor.GUID, x = x, z = z, farx = far.x, farz = far.z })
    end

    function controller:M7Command()
        local source = self.m7_source
        if not source or not self:Source(source.anchor) then
            self:Recover("m7-source-lost-before-command")
            return
        end
        self:Issue("M7-red", "red", source, source.line)
    end

    function controller:ReleaseOrdinary(lease)
        if lease.kind ~= "M7-red" and lease.kind ~= "M7-blue" then
            return release(self, lease)
        end
        local line = lease.record.line
        local r = self.m7_route
        if self.m7_full then
            local x, z = pos(lease.deer)
            local motes = self:Spawn(lease.gem == "red" and "asc_kl_fire_motes" or "asc_kl_ice_motes", x, z)
            if motes then
                motes.Transform:SetScale(2, 2, 2)
            end
        end
        local clear = self.m7_full and function(x, z, size)
            return safe(r, false, x, z, size)
        end or nil
        if lease.kind == "M7-blue" then
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/ice_circle_LP", "asc_kl_ice", 0.6)
            self:Wave(lease, "asc_kl_ice", line, lease.kind, clear)
        else
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/fire_circle_LP", "asc_kl_fire", 0.6)
            self:Wave(
                lease,
                "asc_kl_hotfront",
                { ax = line.bx, az = line.bz, bx = line.ax, bz = line.az },
                lease.kind,
                clear
            )
        end
    end

    function controller:Front(name, x, z, dealer, token, clear, source, branch, lane)
        local fx = front(self, name, x, z, dealer, token, clear, source, branch, lane)
        if fx and token == "M7-red" then
            fx.Transform:SetScale(2.1, 1.35, 2.1)
            fx.AnimState:SetMultColour(1, 0.68, 0.35, 0.78)
        elseif fx and token == "M7-blue" and fx._asc_kl_shards then
            fx._asc_kl_shards.Transform:SetScale(1.1, 0.8, 1.1)
            fx._asc_kl_shards.AnimState:SetMultColour(0.6, 0.85, 1, 0.45)
        end
        return fx
    end

    function controller:PollCommand()
        poll(self)
        if
            self.chain == "M7"
            and self.active
            and not self.recovering
            and self.fire_done
            and self:CountAttacks() == 0
            and (not self.deer or not self.deer:IsValid() or not self.deer.sg:HasStateTag("busy"))
        then
            if not self.m7_full then
                self:Recover("complete")
            elseif self.command_kind == "M7-red" then
                self:M7Deer("blue")
            else
                self:M7Shift()
            end
        end
    end
end

function M.install(api)
    api.AddStategraphState(
        "klaus",
        api.State({
            name = "asc_kl_m7_drop",
            tags = { "busy", "attack" },
            onenter = function(inst)
                inst.components.locomotor:StopMoving()
                inst.AnimState:PlayAnimation("asc_kl_claws")
                inst.components.combat:StartAttack()
                inst:DoFoleySounds()
            end,
            timeline = {
                api.TimeEvent(12 * G.FRAMES, function(inst)
                    local c = inst._asc_kl
                    if c.m7_full then
                        c:M7Drop("red")
                    else
                        c:M7DropLock()
                    end
                end),
                api.TimeEvent(16 * G.FRAMES, function(inst)
                    if inst._asc_kl.m7_full then
                        inst._asc_kl:Warn("M7-drop-blue")
                    end
                end),
                api.TimeEvent(21 * G.FRAMES, function(inst)
                    if inst._asc_kl.m7_full then
                        inst._asc_kl:M7Drop("blue")
                    end
                end),
            },
            events = {
                api.EventHandler("animover", function(inst)
                    local c = inst._asc_kl
                    if inst.AnimState:AnimDone() then
                        if c.m7_full then
                            c:M7Stage(2, "deer")
                            c:M7Deer("red")
                        else
                            c:M7Command()
                        end
                    end
                end),
            },
        })
    )
    api.AddStategraphState(
        "klaus",
        api.State({
            name = "asc_kl_m7_haul",
            tags = { "busy", "attack" },
            onenter = function(e)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_haul", true)
                e:DoFoleySounds()
            end,
        })
    )
    api.AddStategraphState(
        "klaus",
        api.State({
            name = "asc_kl_m7_recover",
            tags = { "busy" },
            onenter = function(e)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_command_pst")
                e.AnimState:PushAnimation("idle_loop", true)
                e.sg:SetTimeout(5)
            end,
            ontimeout = function(e)
                e._asc_kl:Finish()
            end,
        })
    )
end

return M
