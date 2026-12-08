-- Ordinary graph. Capabilities are actual deer casts and actual breakable locks.
local G = rawget(_G, "GLOBAL") or _G
local M = {}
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
local function pointline(x, z, l)
    local dx, dz = l.bx - l.ax, l.bz - l.az
    local den = dx * dx + dz * dz
    local t = den > 0 and math.max(0, math.min(1, ((x - l.ax) * dx + (z - l.az) * dz) / den)) or 0
    return (x - l.ax - t * dx) ^ 2 + (z - l.az - t * dz) ^ 2
end
local function ground(x, z)
    return G.TheWorld.Map:IsPassableAtPoint(x, 0, z) and not G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z))
end
local function linepoints(line, angle)
    local dx, dz = line.bx - line.ax, line.bz - line.az
    local a = (angle or 0) * G.DEGREES
    local cs, sn = math.cos(a), math.sin(a)
    dx, dz = dx * cs - dz * sn, dx * sn + dz * cs
    local points = {}
    local previous = { x = line.ax, z = line.az }
    for i = 1, 8 do
        local t = i / 8
        local p = { x = line.ax + dx * t, z = line.az + dz * t }
        local clear = true
        for k = 1, 4 do
            local u = k / 4
            if not ground(previous.x + (p.x - previous.x) * u, previous.z + (p.z - previous.z) * u) then
                clear = false
                break
            end
        end
        if not clear then
            break
        end
        points[#points + 1] = p
        previous = p
    end
    return points
end
local DEER_RADIUS = 0.85 * 1.5
local function incross(p, cross, radius)
    if type(cross) == "function" then
        return cross(p.x, p.z, radius)
    end
    return cross and (p.x - cross.x) ^ 2 + (p.z - cross.z) ^ 2 <= (cross.clear_radius + (radius or 0.85)) ^ 2
end
local function pathmid(r)
    if r.path and #r.path > 2 then
        local p = r.path[math.ceil(#r.path / 2)]
        return p.x, p.z
    end
    return (r.line.ax + r.line.bx) / 2, (r.line.az + r.line.bz) / 2
end
local function pathdistance(x, z, r)
    if not r.path then
        return pointline(x, z, r.line)
    end
    local distance = math.huge
    for i = 2, #r.path do
        local a, b = r.path[i - 1], r.path[i]
        distance = math.min(distance, pointline(x, z, { ax = a.x, az = a.z, bx = b.x, bz = b.z }))
    end
    return distance
end
local function kept(r)
    return r
        and not r.closed
        and alive(r.owner)
        and alive(r.anchor)
        and not r.anchor._asc_kl_closed
        and r.anchor._asc_kl_owner == r.owner
        and r.anchor._asc_kl_cast == r.cast
        and G.GetTime() < r.expires_at
end
local function skill(c, name)
    c:Trace("skill", { skill = name })
end
local function close(r)
    if not r then
        return
    end
    r.closed = true
    for _, e in ipairs(r.objects) do
        if valid(e) then
            e._asc_kl_closed = true
            e:Remove()
        end
    end
end
function M.attach(c)
    c.ordinary = true
    c.retained = {}
    c.last_root = nil
    c.command_kind = nil
    c.warnings = {}
    c.slots = {}
    local old = {}
    for _, name in ipairs({
        "CountResources",
        "Claw",
        "AnchorLost",
        "PermitValid",
        "NativeDoCast",
        "PollCommand",
        "Finish",
        "Abort",
        "Try",
        "CleanObjects",
        "Spawn",
        "CancelBranch",
        "Recover",
    }) do
        old[name] = c[name]
    end
    function c:RetainedReceipt()
        local rows = {}
        for _, r in ipairs(self.retained) do
            if kept(r) then
                rows[#rows + 1] = {
                    anchor = r.anchor.GUID,
                    owner = self.inst.GUID,
                    source_cast = r.cast,
                    expires_at = r.expires_at,
                    role = "warm",
                    attacks = 0,
                }
            end
        end
        return rows
    end
    function c:Warn(name)
        self.warnings[name] = { at = G.GetTime(), done = false }
        self:Trace("warning", { skill = name, maximum = 0.5 })
    end
    function c:Impact(name)
        local w = self.warnings[name]
        if not w or w.done then
            return
        end
        w.done = true
        local elapsed = G.GetTime() - w.at
        self:Trace("warning-impact", { skill = name, warning_at = w.at, elapsed = elapsed, maximum = 0.5 })
        if elapsed > 0.501 then
            self:Trace("warning-overrun", { skill = name, elapsed = elapsed })
        end
    end
    function c:RememberSlots()
        for _, d in ipairs(self.inst.components.commander:GetAllSoldiers()) do
            if alive(d) and d.gem then
                local x, z = pos(d)
                self.slots[d.gem] = { x = x, z = z }
            end
        end
    end
    c.inst:ListenForEvent("soldierschanged", function()
        c:RememberSlots()
    end)
    c.inst:DoPeriodicTask(0.2, function()
        c:RememberSlots()
    end)
    function c:ActiveResources()
        local n = 0
        for _, e in ipairs(self.objects) do
            if valid(e) then
                n = n + 1
            end
        end
        return n
    end
    function c:CountResources()
        local n = self:ActiveResources()
        for _, r in ipairs(self.retained) do
            for _, e in ipairs(r.objects) do
                if valid(e) then
                    n = n + 1
                end
            end
        end
        return n
    end
    function c:Spawn(name, x, z)
        -- Same owned local collection, a larger finite cap for two real lines.
        if self:CountResources() >= 128 then
            self:Trace("resource-cap", { name = name })
            return
        end
        local e = G.SpawnPrefab(name)
        if not e then
            return
        end
        e.Transform:SetPosition(x, 0, z)
        e._asc_kl_owner = self.inst
        e._asc_kl_cast = self.cast
        self.objects[#self.objects + 1] = e
        return e
    end
    function c:Warm()
        for _, r in ipairs(self.retained) do
            if r.owner == self.inst and kept(r) and not r.consumed then
                return r
            end
            if not kept(r) then
                close(r)
            end
        end
    end
    function c:DeerReady(e, allow_busy, gem)
        if not alive(e) or e.gem ~= (gem or "red") or not e.sg or not e.components.entitytracker then
            return false
        end
        local v = e.components
        return v.entitytracker:GetEntity("keeper") == self.inst
            and self.inst.components.commander:IsSoldier(e)
            and not (e.shouldavoidmagic or v.health.takingfiredamage or (v.hauntable and v.hauntable.panic) or (v.sleeper and v.sleeper:IsAsleep()) or (v.freezable and v.freezable:IsFrozen()) or (v.burnable and v.burnable:IsBurning()))
            and (allow_busy or not e.sg:HasStateTag("busy"))
    end
    function c:FindDeer(gem)
        for _, e in ipairs(self.inst.components.commander:GetAllSoldiers()) do
            if self:DeerReady(e, false, gem) and e:FindCastTargets() then
                return e
            end
        end
    end
    function c:NewLine(ax, az, bx, bz, role)
        for i = 0, 12 do
            local t = i / 12
            if not ground(ax + (bx - ax) * t, az + (bz - az) * t) then
                return
            end
        end
        local a = self:Spawn("asc_kl_anchor", ax, az)
        if not a then
            return
        end
        a._asc_kl_controller = self
        if a._asc_kl_expiry then
            a._asc_kl_expiry:Cancel()
        end
        local r = {
            anchor = a,
            objects = { a },
            owner = self.inst,
            cast = self.cast,
            role = role,
            expires_at = G.GetTime() + 45,
            line = { ax = ax, az = az, bx = bx, bz = bz },
        }
        a._asc_kl_record = r
        if role == "cold" then
            a.AnimState:SetMultColour(0.35, 0.7, 1, 1)
        end
        a._asc_kl_expiry = a:DoTaskInTime(45, function()
            self:AnchorLost(a, "expired")
            close(r)
        end)
        local angle = math.atan2(az - bz, bx - ax) / G.DEGREES
        for i = 1, 7 do
            local t = i / 8
            local e = self:Spawn("asc_kl_link", ax + (bx - ax) * t, az + (bz - az) * t)
            if e then
                e.Transform:SetRotation(angle)
                e._asc_kl_record = r
                r.objects[#r.objects + 1] = e
                if role == "cold" then
                    e.AnimState:SetMultColour(0.35, 0.7, 1, 1)
                end
            end
        end
        self:Trace(
            "anchor-created",
            { entity = a.GUID, x = ax, z = az, health = 34, lifetime = 45, origin = role, source_cast = self.cast }
        )
        return r
    end
    function c:LandAnchor()
        local x, z = self:At(3.3, 1.2)
        local bx, bz = self:At(-3, 0)
        local r = self:NewLine(x, z, bx, bz, "actual-second-claw")
        self.hot = r
        self.anchor = r and r.anchor
        self.line = r and r.line
    end
    function c:Claw(side, index)
        if index == 1 then
            skill(self, "M1")
        end
        self:Impact(index == 1 and "M1" or "M1-2")
        old.Claw(self, side, index)
        if index == 1 and self.chain == "C1" and self.inst:IsUnchained() then
            local x, z = self:At(3.3, -1.2)
            local bx, bz = self:At(0.9, 0)
            self.empty = self:NewLine(x, z, bx, bz, "actual-first-claw-empty")
        end
    end
    function c:AnchorLost(e, reason)
        local r = e._asc_kl_record
        if r then
            r.closed = true
        end
        if not self.active then
            return
        end
        if e == self.anchor then
            self:CancelBranch("anchor-" .. reason)
        end
        if self.intersection and (r == self.warm or r == self.cold) then
            self:Trace("side-source-lost", { source = e.GUID, role = r.role, reason = reason })
        end
        if r == self.empty and not self.airborne then
            self.jump_whiff = true
        end
    end
    function c:PermitValid(l)
        if
            not l
            or self.lease ~= l
            or l.cast ~= self.cast
            or l.revoked
            or not self.active
            or not alive(self.inst)
            or not alive(self.target)
            or self.inst.sg.mem.wantstotransition
            or self.inst:IsUnchained() ~= l.unchained
            or not self:DeerReady(l.deer, true, l.gem or "red")
        then
            return false
        end
        if l.kind == "M3" then
            return true
        end
        if l.record then
            return kept(l.record)
        end
        return self:Source(l.anchor)
    end
    function c:CancelBranch(reason)
        if self.branch_cancelled then
            return
        end
        self.branch_cancelled = true
        self.fire_done = true
        if self.lease then
            self.lease.revoked = true
        end
        self:Trace("branch-cancel", {
            reason = reason,
            cancelled_pending = math.max(0, (self.planned_fronts or 57) - (self.emitted or 0)),
            emitted = self.emitted or 0,
            already_issued = self:CountAttacks(),
        })
    end
    function c:NativeDoCast(deer, l)
        if not l.kind or l.kind == "M2" then
            return old.NativeDoCast(self, deer, l)
        end
        if self.lease ~= l or l.cast ~= self.cast or l.deer ~= deer or l.called then
            return nil
        end
        if not self:PermitValid(l) then
            self:CancelBranch("native-cast-ineligible")
            return nil
        end
        l.called = true
        deer.components.timer:StopTimer("deercast_cd")
        deer.components.timer:StartTimer("deercast_cd", deer.castcd)
        self:Trace("deer-cast-authorized", {
            deer = deer.GUID,
            gem = deer.gem,
            keeper = self.inst.GUID,
            source = l.anchor and l.anchor.GUID or false,
            native_state = deer.sg.currentstate.name,
            release_once = true,
            skill = l.kind,
        })
        local spell = { controller = self }
        function spell:IsValid()
            return self.controller:PermitValid(l)
        end
        function spell:TriggerFX()
            if l.triggered then
                return
            end
            l.triggered = true
            if not self.controller:PermitValid(l) then
                return
            end
            self.controller:ReleaseOrdinary(l)
        end
        return { spell }
    end
    function c:Issue(kind, gem, record, line)
        local deer = self:FindDeer(gem)
        if not deer then
            self:Recover("no-eligible-" .. gem)
            return
        end
        self.phase = kind .. "-command"
        self.command_kind = kind
        self.fire_done = false
        self.branch_cancelled = false
        self.emitted = 0
        self.deer = deer
        self.command_line = line
        self:Warn(kind)
        if kind == "M2" then
            local x, z = pos(self.target)
            self.locked_origin = { x = x, z = z }
            self.fire_paths = {}
            self.planned_fronts = 1
            for lane = 1, 7 do
                local a = (self.angle + (lane - 1) * 360 / 7) * G.DEGREES
                local points = {}
                local previous = { x = x, z = z }
                for i = 1, 8 do
                    local t = i / 8
                    local radius, sway = 7.2 * t, 1.25 * math.sin(t * math.pi * 2)
                    local p = {
                        x = x + math.cos(a) * radius + math.sin(a) * sway,
                        z = z - math.sin(a) * radius + math.cos(a) * sway,
                    }
                    local clear = true
                    for k = 1, 4 do
                        local u = k / 4
                        if not ground(previous.x + (p.x - previous.x) * u, previous.z + (p.z - previous.z) * u) then
                            clear = false
                            break
                        end
                    end
                    if not clear then
                        break
                    end
                    points[#points + 1] = p
                    previous = p
                end
                self.fire_paths[lane] = points
                self.planned_fronts = self.planned_fronts + #points * 3
            end
            self:Spawn("asc_kl_target", x, z)
            self:Trace("fire-origin-locked", {
                x = x,
                z = z,
                source = record.anchor.GUID,
                target = self.target.GUID,
                lanes = 7,
                radius = 7.2,
                sway = 1.25,
                homing = false,
            })
            local lengths = {}
            for lane, path in ipairs(self.fire_paths) do
                lengths[lane] = #path
            end
            self:Trace("fire-paths-prepared", {
                lengths = lengths,
                planned = self.planned_fronts,
                rounds = 3,
                truncated = self.planned_fronts ~= 169,
                source = record.anchor.GUID,
            })
        end
        self.lease = {
            controller = self,
            cast = self.cast,
            deer = deer,
            anchor = record and record.anchor,
            record = record,
            gem = gem,
            kind = kind,
            unchained = self.inst:IsUnchained(),
        }
        local x, z = line.ax, line.az
        self.inst:ForceFacePoint(x, 0, z)
        self:Trace(
            "command",
            { deer = deer.GUID, gem = gem, source = record and record.anchor.GUID or false, x = x, z = z, skill = kind }
        )
        self.inst.sg:GoToState("asc_kl_command", self)
    end
    function c:SendCommand()
        local l = self.lease
        if not self:PermitValid(l) or l.deer.sg:HasStateTag("busy") then
            self:CancelBranch("command-unavailable")
            return
        end
        local line = self.command_line or self.line
        local aim = l.kind == "M2" and self.locked_origin or { x = line.bx, z = line.bz }
        l.deer:ForceFacePoint(aim.x, 0, aim.z)
        l.deer._asc_kl_lease = l
        l.sent = true
        l.response_deadline = G.GetTime() + 2
        l.deer:PushEvent("deercast")
        self:Trace(
            "deer-command-received",
            { deer = l.deer.GUID, state = l.deer.sg.currentstate.name, skill = l.kind or "M2" }
        )
    end
    function c:Command()
        if self.chain == "C3" then
            self:Recover("C3-claws-complete")
            return
        end
        skill(self, "M2")
        self.command_kind = "M2"
        self.command_line = self.line
        if not self.hot or not kept(self.hot) then
            self:Recover("no-anchor")
            return
        end
        self:Issue("M2", "red", self.hot, self.line)
    end
    function c:DamageLocal(dealer, x, z, radius, token, clear)
        if not alive(dealer) then
            return
        end
        local seen = self.hits[token] or {}
        self.hits[token] = seen
        for _, e in
            ipairs(
                G.TheSim:FindEntities(
                    x,
                    0,
                    z,
                    radius + 2,
                    { "_combat" },
                    { "INLIMBO", "FX", "playerghost", "deergemresistance", "asc_kl_resource" }
                )
            )
        do
            if
                alive(e)
                and e ~= self.inst
                and not seen[e.GUID]
                and e.components.combat
                and dealer.components.combat:CanTarget(e)
            then
                local ex, ez = pos(e)
                local rr = radius + e:GetPhysicsRadius(0)
                if
                    (ex - x) ^ 2 + (ez - z) ^ 2 <= rr * rr
                    and not incross({ x = ex, z = ez }, clear, e:GetPhysicsRadius(0))
                then
                    seen[e.GUID] = true
                    local combat = dealer.components.combat
                    local olddamage, oldrange = combat.defaultdamage, combat.ignorehitrange
                    local before = e.components.health.currenthealth
                    -- 20 HP against the reference wood armour without a forcefield.
                    local raw = token == "M7-blue" and 100 or (token == "M8" and 45 or 37.5)
                    combat:SetDefaultDamage(self:OrdinaryScaledDamage(raw))
                    combat.ignorehitrange = true
                    local ok, err = pcall(combat.DoAttack, combat, e)
                    combat:SetDefaultDamage(olddamage)
                    combat.ignorehitrange = oldrange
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
    end
    function c:Front(name, x, z, dealer, token, clear, source, branch, lane)
        local radius = (name == "asc_kl_flame" or name == "asc_kl_hotfront" or name == "asc_kl_ice") and DEER_RADIUS
            or 0.85
        if incross({ x = x, z = z }, clear, radius) then
            self:Trace("front-gap", { skill = token, x = x, z = z })
            return
        end
        local fx = self:Spawn(name, x, z)
        if not fx then
            return
        end
        if name == "asc_kl_ice" then
            fx._asc_kl_shards = self:Spawn("asc_kl_ice_shards", x, z)
        end
        self:Impact(branch or token)
        local lifetime = token:sub(1, 7) == "M2-fire" and 0.65 or 0.55
        local until_at = G.GetTime() + lifetime
        self.fronts[#self.fronts + 1] = { fx = fx, until_at = until_at }
        self:Trace("ordinary-front", {
            skill = token,
            entity = fx.GUID,
            x = x,
            z = z,
            radius = radius,
            until_at = until_at,
            clear_radius = type(clear) == "table" and clear.clear_radius or 0,
            branch = branch or token,
            dealer = dealer.GUID,
            source = source and source.GUID or false,
            lane = lane or 0,
        })
        local function hit()
            self:DamageLocal(dealer, x, z, radius, token, clear)
        end
        hit()
        for _, d in ipairs({ 0.15, 0.3, 0.45 }) do
            self:After(d, hit)
        end
        if lifetime > 0.6 then
            self:After(0.6, hit)
        end
        return fx
    end
    function c:Wave(l, name, line, token, clear, reverse, arrive)
        self.phase = token .. "-front"
        self.emitted = 0
        self.planned_fronts = 0
        local rounds = (l.kind == "M3" or l.kind == "M4-cold") and 3 or 1
        local paths = l.kind == "M4-hot" and self.warm.path and { self.warm.path } or { linepoints(line, 0) }
        if l.gem == "blue" then
            paths = { linepoints(line, 0), linepoints(line, -45), linepoints(line, 45) }
            self:Trace("cold-pattern", {
                skill = l.kind,
                lanes = 3,
                rounds = rounds,
                angles = { 0, -45, 45 },
                source = l.anchor and l.anchor.GUID or false,
                ax = line.ax,
                az = line.az,
                bx = line.bx,
                bz = line.bz,
            })
            local lengths = {}
            for lane, path in ipairs(paths) do
                lengths[lane] = #path
            end
            self:Trace(
                "cold-paths-prepared",
                { skill = l.kind, lengths = lengths, truncated = #paths[1] ~= 8 or #paths[2] ~= 8 or #paths[3] ~= 8 }
            )
        end
        local first, last = nil, 0
        local central_last_issued = false
        for _, path in ipairs(paths) do
            for i, p in ipairs(path) do
                if ground(p.x, p.z) and not incross(p, clear, DEER_RADIUS) then
                    first = math.min(first or i, i)
                    last = math.max(last, i)
                    self.planned_fronts = self.planned_fronts + 1
                end
            end
        end
        if not first then
            self.fire_done = true
            return
        end
        self.planned_fronts = self.planned_fronts * rounds
        local span = (last - first) * 0.28 + 0.6
        for round = 1, rounds do
            local roundid = round
            local damage_token = round == 1 and token or token .. "-" .. round
            for lane, path in ipairs(paths) do
                for i, p in ipairs(path) do
                    if i >= first and ground(p.x, p.z) and not incross(p, clear, DEER_RADIUS) then
                        local laneid, index = lane, i
                        local point = p
                        self:After((roundid - 1) * span + (i - first) * 0.28, function()
                            if not self:PermitValid(l) then
                                self:CancelBranch("side-source-ineligible")
                                return
                            end
                            if
                                self:Front(
                                    name,
                                    point.x,
                                    point.z,
                                    l.deer,
                                    damage_token,
                                    clear,
                                    l.anchor,
                                    l.kind,
                                    laneid
                                )
                            then
                                self.emitted = self.emitted + 1
                                if roundid == rounds and laneid == 1 and index == 8 then
                                    central_last_issued = true
                                end
                            else
                                self:CancelBranch("spawn-failed")
                            end
                        end)
                    end
                end
            end
        end
        self:After(span * rounds, function()
            if self.lease ~= l then
                return
            end
            self.fire_done = true
            if
                arrive
                and #paths[1] == 8
                and central_last_issued
                and not self.branch_cancelled
                and self:PermitValid(l)
            then
                arrive()
            end
        end)
    end
    function c:Fire(l)
        self.phase = "M2-fire"
        self.emitted = 0
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/fire_circle_LP", "asc_kl_fire", 0.45)
        local origin = self.locked_origin
        local r = self.hot
        local fx = self:Front("asc_kl_flame", origin.x, origin.z, l.deer, "M2-fire", nil, l.anchor, "M2", 0)
        if not fx then
            self:CancelBranch("spawn-failed")
            return
        end
        self.emitted = 1
        self:Trace("fire-segment", {
            index = 0,
            lane = 0,
            source = l.anchor.GUID,
            deer = l.deer.GUID,
            entity = fx.GUID,
            x = origin.x,
            z = origin.z,
            radius = DEER_RADIUS,
            until_at = G.GetTime() + 0.65,
        })
        self:Trace("fire-pattern", {
            lanes = 7,
            steps = 8,
            radius = 7.2,
            sway = 1.25,
            source = l.anchor.GUID,
            rounds = 3,
            origin_x = origin.x,
            origin_z = origin.z,
            homing = false,
        })
        self:Warn("M2-S")
        for _, e in ipairs(r.objects) do
            if e ~= r.anchor and valid(e) then
                e:Remove()
            end
        end
        r.objects = { r.anchor }
        r.issued_paths = {}
        r.warm_lane = 3
        for lane in ipairs(self.fire_paths) do
            r.issued_paths[lane] = { { x = origin.x, z = origin.z } }
        end
        for round = 1, 3 do
            local roundid = round
            local delay = (round - 1) * 3.9
            local token = round == 1 and "M2-fire" or "M2-fire-" .. round
            local warning = round == 1 and "M2-S" or "M2-S-" .. round
            if round > 1 then
                self:After(delay, function()
                    if self:PermitValid(l) then
                        self:Warn(warning)
                    end
                end)
            end
            for lane, path in ipairs(self.fire_paths) do
                for i, p in ipairs(path) do
                    local laneid, index, point = lane, i, p
                    local previous = i > 1 and path[i - 1] or origin
                    local tangent = math.atan2(previous.z - point.z, point.x - previous.x) / G.DEGREES
                    self:After(delay + i * 0.4, function()
                        if not self:PermitValid(l) then
                            self:CancelBranch("branch-ineligible")
                            return
                        end
                        local head =
                            self:Front("asc_kl_flame", point.x, point.z, l.deer, token, nil, l.anchor, warning, laneid)
                        if not head then
                            self:CancelBranch("spawn-failed")
                            return
                        end
                        self.emitted = self.emitted + 1
                        if roundid == 1 then
                            r.issued_paths[laneid][#r.issued_paths[laneid] + 1] = point
                        end
                        self:Trace("fire-segment", {
                            index = index,
                            lane = laneid,
                            round = roundid,
                            source = l.anchor.GUID,
                            deer = l.deer.GUID,
                            entity = head.GUID,
                            x = point.x,
                            z = point.z,
                            radius = DEER_RADIUS,
                            until_at = G.GetTime() + 0.65,
                        })
                        if roundid == 1 then
                            self:After(0.67, function()
                                local link = self:Spawn("asc_kl_link", point.x, point.z)
                                if link then
                                    link.Transform:SetRotation(tangent)
                                    link.AnimState:SetAddColour(0.3, 0.08, 0, 0)
                                    if laneid == r.warm_lane then
                                        link._asc_kl_record = r
                                        r.objects[#r.objects + 1] = link
                                    end
                                end
                            end)
                        end
                    end)
                end
            end
        end
        self:After(3 * 3.9, function()
            if self.lease == l then
                self.fire_done = true
            end
        end)
    end
    function c:ReleaseOrdinary(l)
        if l.kind == "M3" then
            skill(self, "M3")
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/ice_circle_LP", "asc_kl_ice", 0.45)
            local line = self.command_line
            self:Wave(l, "asc_kl_ice", line, "M3", nil, false, function()
                self.cold = self:NewLine(line.bx, line.bz, line.ax, line.az, "cold")
                self:Trace(
                    "cold-arrived",
                    { source = self.cold and self.cold.anchor.GUID or false, x = line.bx, z = line.bz }
                )
            end)
        elseif l.kind == "M4-hot" then
            self.inst.SoundEmitter:PlaySound(
                "dontstarve/creatures/together/deer/fx/fire_circle_LP",
                "asc_kl_fire",
                0.45
            )
            self:Wave(l, "asc_kl_hotfront", self.warm.line, "M4", self.intersection, false)
        elseif l.kind == "M4-cold" then
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/deer/fx/ice_circle_LP", "asc_kl_ice", 0.45)
            self:Wave(l, "asc_kl_ice", self.cold.line, "M4", self.intersection, false)
        end
    end
    function c:BeginCold()
        local blue = self:FindDeer("blue")
        if not blue then
            self:Recover("no-blue")
            return
        end
        local warm = self:Warm()
        self.warm = warm
        local bx, bz = pos(blue)
        local tx, tz = pos(self.target)
        if warm then
            tx, tz = pathmid(warm)
        end
        local dx, dz = tx - bx, tz - bz
        local len = math.sqrt(dx * dx + dz * dz)
        if len < 1 then
            dx, dz, len = 1, 0, 1
        end
        local line = { ax = bx, az = bz, bx = tx + dx / len * 3, bz = tz + dz / len * 3 }
        for i = 0, 12 do
            local t = i / 12
            if not ground(line.ax + (line.bx - line.ax) * t, line.az + (line.bz - line.az) * t) then
                self:Recover("cold-route-blocked")
                return
            end
        end
        self:Trace(
            "cold-route-locked",
            { ax = bx, az = bz, bx = line.bx, bz = line.bz, warm = warm and warm.anchor.GUID or false }
        )
        -- The inert chain previews the fixed route; no damage before the real blue cast.
        for _, angle in ipairs({ 0, -45, 45 }) do
            for _, p in ipairs(linepoints(line, angle)) do
                if ground(p.x, p.z) then
                    local e = self:Spawn("asc_kl_link", p.x, p.z)
                    if e then
                        e.Transform:SetRotation(math.atan2(line.az - line.bz, line.bx - line.ax) / G.DEGREES - angle)
                        e.AnimState:SetMultColour(0.3, 0.65, 1, 0.45)
                    end
                end
            end
        end
        self:Issue("M3", "blue", nil, line)
    end
    function c:CommitIntersection()
        if not kept(self.warm) or self.warm.consumed or not kept(self.cold) then
            self:Recover("no-real-intersection")
            return
        end
        local x, z = pathmid(self.warm)
        if pathdistance(x, z, self.cold) > 0.05 then
            self:Recover("lines-do-not-cross")
            return
        end
        for i = 0, 7 do
            local a = i * math.pi / 4
            if not ground(x + math.cos(a) * 1.75, z + math.sin(a) * 1.75) then
                self:Recover("crossing-ground-blocked")
                return
            end
        end
        self.warm.consumed = true
        self.cold.consumed = true
        self.intersection = {
            x = x,
            z = z,
            clear_radius = 1.25,
            warm = self.warm.anchor.GUID,
            cold = self.cold.anchor.GUID,
            consumed_once = true,
        }
        self:Trace("intersection-committed", self.intersection)
        skill(self, "M4")
        self:Spawn("asc_kl_gap", x, z)
        self:Issue("M4-hot", "red", self.warm, self.warm.line)
    end
    function c:PollCommand()
        if not self.active then
            return
        end
        if not alive(self.target) then
            self:Abort("target-lost", true)
            return
        end
        local l = self.lease
        if l and not self.branch_cancelled and not self:PermitValid(l) then
            self:CancelBranch("deer-or-source-ineligible")
        end
        if l and l.sent and not l.started and not self.branch_cancelled and G.GetTime() > l.response_deadline then
            self:CancelBranch("native-deer-response-deadline")
        end
        if not self.fire_done or self:CountAttacks() > 0 or magic(self.deer) then
            return
        end
        self.inst.SoundEmitter:KillSound("asc_kl_ice")
        self.inst.SoundEmitter:KillSound("asc_kl_fire")
        local kind = self.command_kind
        if kind == "M2" then
            if self.inst:IsUnchained() and self.emitted > 0 and kept(self.empty) and self.empty ~= self.hot then
                self:BeginJump()
            else
                self:Recover("complete")
            end
        elseif kind == "M3" then
            if not self.branch_cancelled and kept(self.cold) and kept(self.warm) and not self.warm.consumed then
                self:CommitIntersection()
            else
                self:Recover("M3-single-complete")
            end
        elseif kind == "M4-hot" then
            self:Issue("M4-cold", "blue", self.cold, self.cold.line)
        elseif kind == "M4-cold" then
            self:BeginRecoil()
        end
    end
    function c:BeginRecoil()
        skill(self, "M8")
        self.phase = "M8"
        self.inst.sg:GoToState("asc_kl_recoil", self)
        self:Warn("M8")
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        self.recoil_done = false
        local n = 0
        local duration = 3
        for _, r in ipairs({ self.warm, self.cold }) do
            if kept(r) then
                n = n + 1
                local side = n
                local points = {}
                local bx, bz = pos(self.inst)
                if r.path then
                    for i = #r.path, 1, -1 do
                        points[#points + 1] = r.path[i]
                    end
                    points[#points + 1] = { x = bx, z = bz }
                else
                    points = linepoints({ ax = r.line.ax, az = r.line.az, bx = bx, bz = bz }, 0)
                end
                local first = nil
                for i, p in ipairs(points) do
                    if not incross(p, self.intersection) then
                        first = i
                        break
                    end
                end
                if first then
                    for i = first, #points do
                        local p = points[i]
                        if not incross(p, self.intersection) then
                            local delay = 0.3 + (i - first) * 0.25 + (side - 1) * 0.12
                            local point = p
                            duration = math.max(duration, delay + 0.6)
                            self:After(delay, function()
                                if kept(r) then
                                    self:Front(
                                        "asc_kl_chainhead",
                                        point.x,
                                        point.z,
                                        self.inst,
                                        "M8",
                                        self.intersection,
                                        r.anchor,
                                        "M8"
                                    )
                                end
                            end)
                        end
                    end
                end
            end
        end
        self:After(duration, function()
            self.recoil_done = true
            close(self.warm)
            close(self.cold)
            self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/lock_break")
        end)
    end
    function c:BeginJump()
        local r = self.empty
        local bx, bz = pos(self.inst)
        local x, z = r.line.ax, r.line.az
        for i = 1, 12 do
            local t = i / 12
            if not ground(bx + (x - bx) * t, bz + (z - bz) * t) then
                self:Recover("hook-route-blocked")
                return
            end
        end
        skill(self, "M5")
        self.phase = "M5"
        self.jump = { x = x, z = z, fromx = bx, fromz = bz, angle = math.atan2(bz - z, x - bx) / G.DEGREES }
        self.jump_whiff = false
        self.airborne = false
        self:Warn("M5")
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        self.hook_links = {}
        for i = 1, 7 do
            local e = self:Spawn("asc_kl_link", bx, bz)
            if e then
                self.hook_links[#self.hook_links + 1] = e
            end
        end
        for k = 0, 9 do
            self:After(k * 0.05, function()
                local ox, oz = pos(self.inst)
                for i, e in ipairs(self.hook_links) do
                    if valid(e) then
                        if self.jump_whiff then
                            e:Remove()
                        else
                            local t = i / 8
                            e.Transform:SetPosition(ox + (x - ox) * t, (1 - t) * 1.3, oz + (z - oz) * t)
                            e.AnimState:SetAddColour(0.4, 0.2, 0, 0)
                        end
                    end
                end
            end)
        end
        self.inst:ForceFacePoint(x, 0, z)
        self.inst.sg:GoToState("asc_kl_jump", self)
        self:Trace("hook-locked", { source = r.anchor.GUID, x = x, z = z, fromx = bx, fromz = bz, retarget = false })
    end
    function c:Takeoff()
        if self.jump_whiff or not kept(self.empty) then
            self:Trace("hook-whiff", { reason = "source-broken-before-takeoff" })
            return
        end
        local j = self.jump
        local x, z = pos(self.inst)
        local len = math.sqrt((j.x - x) ^ 2 + (j.z - z) ^ 2)
        self.airborne = true
        self.inst.components.locomotor:EnableGroundSpeedMultiplier(false)
        self.inst.components.locomotor:Clear()
        local scale = self.inst.Transform:GetScale()
        self.jump_world_speed = math.min(24, len / (6 * G.FRAMES))
        self.jump_speed = self.jump_world_speed / math.max(0.1, math.abs(scale))
        self.jump_moving = true
        self.inst.Transform:SetRotation(j.angle)
        self.inst.Physics:SetMotorVel(self.jump_speed, 0, 0)
        close(self.empty)
        self:Trace("jump-takeoff", {
            x = j.x,
            z = j.z,
            committed = true,
            fromx = x,
            fromz = z,
            angle = j.angle,
            scale = scale,
            world_speed = self.jump_world_speed,
            motor_speed = self.jump_speed,
        })
    end
    function c:StopMotion()
        self.jump_moving = false
        self.inst.Physics:Stop()
        self.inst.components.locomotor:EnableGroundSpeedMultiplier(true)
    end
    function c:Land()
        self:StopMotion()
        for _, e in ipairs(self.hook_links or {}) do
            if valid(e) then
                e:Remove()
            end
        end
        if not self.airborne then
            return
        end
        self:Impact("M5")
        local x, z = pos(self.inst)
        self:Spawn("asc_kl_impact", x, z)
        self:DamageLocal(self.inst, x, z, 2.1, "M5")
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/step")
        G.ShakeAllCameras(G.CAMERASHAKE.FULL, 0.4, 0.035, 0.2, self.inst, 25)
        self:Trace("jump-land", {
            x = x,
            z = z,
            lockedx = self.jump.x,
            lockedz = self.jump.z,
            error = math.sqrt((x - self.jump.x) ^ 2 + (z - self.jump.z) ^ 2),
        })
    end
    function c:BeginSweep()
        skill(self, "M6")
        self.phase = "M6"
        self.inst.sg:GoToState("asc_kl_sweep", self)
        self:Warn("M6")
        local present = {}
        for _, d in ipairs(self.inst.components.commander:GetAllSoldiers()) do
            if alive(d) then
                present[d.gem] = true
            end
        end
        local slot = not present.red and self.slots.red or not present.blue and self.slots.blue
        local bx, bz = pos(self.inst)
        local a = self.angle * G.DEGREES
        local side = slot and ((slot.x - bx) * math.sin(a) + (slot.z - bz) * math.cos(a)) or 1
        self.sweep_sign = side >= 0 and 1 or -1
        if slot then
            self.inst:ForceFacePoint(slot.x, 0, slot.z)
        end
        self.inst.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/chain_foley")
        self:After(0.14, function()
            self.inst.Transform:SetRotation(self.angle)
        end)
        self:Trace(
            "lost-deer-sweep",
            { actual_soldiers = self.inst.components.commander:GetNumSoldiers(), angle = self.angle }
        )
        for i = 1, 9 do
            self:After(0.3 + (i - 1) * 0.13, function()
                local a = (self.angle + self.sweep_sign * (-130 + (i - 1) * 18.75)) * G.DEGREES
                local x, z = pos(self.inst)
                self:Front("asc_kl_chainhead", x + math.cos(a) * 3.8, z - math.sin(a) * 3.8, self.inst, "M6")
            end)
        end
    end
    function c:AfterSweep()
        local x, z = pos(self.target)
        local bx, bz = pos(self.inst)
        local dx, dz = x - bx, z - bz
        local angle = self.angle * G.DEGREES
        local d = math.sqrt(dx * dx + dz * dz)
        if d <= 5 and d > 0.01 and (dx * math.cos(angle) - dz * math.sin(angle)) / d > 0.5 then
            self.inst:ForceFacePoint(x, 0, z)
            self.angle = self.inst.Transform:GetRotation()
            self.inst.sg:GoToState("asc_kl_claw", self)
        else
            self:Recover("M6-target-left")
        end
    end
    function c:Finish()
        local keep = self.chain == "C1"
            and self.emitted > 0
            and not self.branch_cancelled
            and not self.jump
            and kept(self.hot)
        if keep then
            local path = self.hot.issued_paths and self.hot.issued_paths[self.hot.warm_lane]
            if not path or #path < 3 then
                keep = false
            else
                self.hot.path = path
            end
        end
        if keep then
            for _, r in ipairs(self.retained) do
                close(r)
            end
            self.retained = { self.hot }
            self.hot.role = "warm"
            local remaining = {}
            for _, e in ipairs(self.objects) do
                if e._asc_kl_record ~= self.hot then
                    remaining[#remaining + 1] = e
                end
            end
            self.objects = remaining
            for _, e in ipairs(self.hot.objects) do
                if valid(e) then
                    e.AnimState:SetAddColour(0.3, 0.08, 0, 0)
                end
            end
            self:Trace("warm-retained", {
                source = self.hot.anchor.GUID,
                owner = self.inst.GUID,
                source_cast = self.hot.cast,
                expires_at = self.hot.expires_at,
                attacks = 0,
                path = self.hot.path or false,
                lane = self.hot.warm_lane or false,
            })
        end
        old.Finish(self)
        self.next_at = G.GetTime() + 3
        self.last_root = self.chain
    end
    function c:Recover(reason)
        self.inst.SoundEmitter:KillSound("asc_kl_ice")
        old.Recover(self, reason)
    end
    function c:CleanObjects()
        old.CleanObjects(self)
        -- Consumed/expired warm sources cannot be resurrected by an old callback.
        local retained = {}
        for _, r in ipairs(self.retained) do
            if kept(r) and not r.consumed then
                retained[#retained + 1] = r
            else
                close(r)
            end
        end
        self.retained = retained
    end
    function c:Abort(reason, idle)
        self:StopMotion()
        self.inst.SoundEmitter:KillSound("asc_kl_ice")
        old.Abort(self, reason, idle)
        for _, r in ipairs(self.retained) do
            close(r)
        end
        self.retained = {}
    end
    function c:Try()
        if self.active then
            return true
        end
        local e = self.inst
        local target = e.components.combat.target
        if
            not alive(e)
            or not alive(target)
            or e.sg:HasStateTag("busy")
            or e.sg.mem.wantstotransition
            or e.sg.mem.sleeping
        then
            return false
        end
        if G.GetTime() < self.next_at then
            return true
        end
        local count = e.components.commander:GetNumSoldiers()
        if count >= 2 then
            self.had_pair = true
        end
        local root = e._asc_kl_chain or "NORMAL"
        if root == "NORMAL" then
            if count < 2 and (e.enraged or self.had_pair) then
                root = "C3"
            elseif self:Warm() and self:FindDeer("blue") then
                root = "C2"
            elseif self.last_root == "C1" and self:FindDeer("blue") then
                root = "C2"
            else
                root = "C1"
            end
        end
        if root == "C3" and (count >= 2 or not e.enraged) then
            return false
        end
        if root == "C1" and not self:FindDeer("red") or root == "C2" and not self:FindDeer("blue") then
            return false
        end
        self.active = true
        self.recovering = false
        self.chain = root
        self.cast = self.cast + 1
        self.target = target
        self.warnings = {}
        for _, d in ipairs(e.components.commander:GetAllSoldiers()) do
            if alive(d) then
                d.components.combat:SetTarget(nil)
            end
        end
        self.anchor = nil
        self.lease = nil
        self.deer = nil
        self.line = nil
        self.hot = nil
        self.cold = nil
        self.warm = nil
        self.empty = nil
        self.command_kind = nil
        self.jump = nil
        self.airborne = false
        self.intersection = nil
        self.branch_cancelled = false
        self.fire_done = false
        self.emitted = 0
        self.hits = {}
        self.wave_count = 8
        local x, z = pos(target)
        e:ForceFacePoint(x, 0, z)
        self.angle = e.Transform:GetRotation()
        self.phase = root == "C2" and "M3" or root == "C3" and "M6" or "M1"
        self:Trace("begin", {
            target = target.GUID,
            unchained = e:IsUnchained(),
            enraged = e.enraged or false,
            root = "natural-doattack",
        })
        if root == "C2" then
            self:BeginCold()
        elseif root == "C3" then
            self:BeginSweep()
        else
            e.sg:GoToState("asc_kl_claw", self)
        end
        return true
    end
end
function M.install(api)
    local State, EventHandler, TimeEvent = api.State, api.EventHandler, api.TimeEvent
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_recoil",
            tags = { "busy", "attack" },
            onenter = function(e)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_haul")
                e.sg:SetTimeout(6)
                e:DoFoleySounds()
            end,
            onupdate = function(e)
                local c = e._asc_kl
                if c.recoil_done and c:CountAttacks() == 0 then
                    c:Recover("complete")
                end
            end,
            ontimeout = function(e)
                e._asc_kl:Abort("recoil-deadline", true)
            end,
        })
    )
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_jump",
            tags = { "busy", "attack", "longattack", "jumping" },
            onenter = function(e)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_jump")
                e.components.combat:StartAttack()
            end,
            onupdate = function(e)
                local c = e._asc_kl
                if c.jump_moving then
                    e.Transform:SetRotation(c.jump.angle)
                    e.Physics:SetMotorVel(c.jump_speed, 0, 0)
                end
            end,
            timeline = {
                TimeEvent(2 * G.FRAMES, function(e)
                    e.SoundEmitter:PlaySound("dontstarve/creatures/together/klaus/attack_3")
                end),
                TimeEvent(8 * G.FRAMES, function(e)
                    e._asc_kl:Takeoff()
                end),
                TimeEvent(14 * G.FRAMES, function(e)
                    e._asc_kl:Land()
                end),
            },
            events = {
                EventHandler("animover", function(e)
                    if e.AnimState:AnimDone() then
                        e._asc_kl:Recover("complete")
                    end
                end),
            },
            onexit = function(e)
                e._asc_kl:StopMotion()
            end,
        })
    )
    api.AddStategraphState(
        "klaus",
        State({
            name = "asc_kl_sweep",
            tags = { "busy", "attack" },
            onenter = function(e)
                e.components.locomotor:StopMoving()
                e.AnimState:PlayAnimation("asc_kl_sweep")
                e:DoFoleySounds()
                e.sg:SetTimeout(2.5)
            end,
            ontimeout = function(e)
                e._asc_kl:AfterSweep()
            end,
        })
    )
end
return M
