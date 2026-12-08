local M = {}
function M.install(C, G, geo)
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
    function C:WantM7()
        return alive(self.inst)
            and self.inst.components.health:GetPercent() <= 0.5
            and G.GetTime() >= (self.m7_ready or 0)
    end
    function C:TryM7(target)
        local i = self.inst
        target = target or i.components.combat.target
        if
            not self:WantM7()
            or self.active
            or i:IsAsleep()
            or i.sg:HasStateTag("busy")
            or not alive(target)
            or not target:HasTag("player")
            or target:HasTag("notarget")
            or G.GetTime() < (self.quiet_until or 0)
        then
            return false
        end
        local x, z = pos(i)
        local tx, tz = pos(target)
        self.chain = "M7"
        self.cast = self.cast + 1
        self.active = true
        self.target = target
        self.hits = {}
        self.heat = {}
        self.pressure = 0
        self.emitted = false
        self.waves = {}
        self.brain_owned = i.brain ~= nil and not i.brain.stopped
        if self.brain_owned then
            i.brain:Stop("asc_mw")
        end
        i.components.locomotor:Stop()
        i:ClearBufferedAction()
        i.Physics:Stop()
        i:SwitchToSixFaced()
        i:ForceFacePoint(tx, 0, tz)
        self.rot = i.Transform:GetRotation()
        self.base_rot = self.rot
        self.cold_angle = self.rot - 90
        self.origin = { x = x, z = z }
        self.m7_ready = G.GetTime() + 90
        i.sg:GoToState("asc_mw_cast")
        self:Phase("M7-P1-pre", "asc_mw_m7_charge")
        i.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pre_f0")
        self:Trace("begin", {
            target = target.GUID,
            natural = "native-health-threshold-current-combat-target",
            rotation = self.rot,
            cold_angle = self.cold_angle,
            initial_distance = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2),
            health = i.components.health.currenthealth,
            threshold = 0.5,
        })
        return true
    end
    function C:M7MoveStart()
        local x, z = pos(self.inst)
        self.m7_motion = { x = x, z = z, start_x = x, start_z = z, travel = 0, last_move = G.GetTime() }
        self.inst.Physics:SetMotorVelOverride(10, 0, 0)
    end
    function C:M7MoveStep(dt)
        local m = self.m7_motion
        local x, z = pos(self.inst)
        local dx, dz = x - m.x, z - m.z
        local a = self.base_rot * math.pi / 180
        local forward = dx * math.cos(a) - dz * math.sin(a)
        local side = math.abs((x - m.start_x) * math.sin(a) + (z - m.start_z) * math.cos(a))
        local now = G.GetTime()
        local discontinuity = forward > 10 * math.max(dt, 0.034) + 0.65
        if forward > 0.01 and not discontinuity then
            m.travel = m.travel + forward
            m.last_move = now
        end
        self:Trace(
            "M7-motion-segment",
            { x = x, z = z, forward = forward, travel = m.travel, side = side, discontinuity = discontinuity }
        )
        m.x, m.z = x, z
        local blocked = discontinuity
            or forward < -0.03
            or side > 0.25
            or now - m.last_move > 0.2
            or not self:PathClear(self.base_rot, math.min(0.5, math.max(0.01, 12 - m.travel)))
        if m.travel >= 11.92 or blocked then
            self.inst.Physics:ClearMotorVelOverride()
            self.inst.Physics:Stop()
            self:Trace("M7-motion-finish", { travel = m.travel, blocked = blocked })
            return true
        end
        self.inst.Physics:SetMotorVelOverride(math.min(10, (12 - m.travel) / math.max(dt, 0.034)), 0, 0)
        return false
    end
    function C:M7Jet(angle, front, width, physical, planar, token, now)
        if front >= 3 then
            local x, z = pos(self.inst)
            local ax, az = geo.ray(x, z, angle, 3)
            local bx, bz = geo.ray(x, z, angle, front)
            for _, v in
                ipairs(
                    G.TheSim:FindEntities(
                        x,
                        0,
                        z,
                        front + 2,
                        { "_combat" },
                        { "FX", "INLIMBO", "playerghost", "lunar_aligned" }
                    )
                )
            do
                if alive(v) then
                    local px, pz = pos(v)
                    local bearing = math.atan2(z - pz, px - x) * 180 / math.pi
                    local cold = math.abs((bearing - self.cold_angle + 180) % 360 - 180) <= 22
                    if not cold and geo.capsule(px, pz, ax, az, bx, bz, width + v:GetPhysicsRadius(0)) then
                        self:Damage(v, physical, planar, token)
                    end
                end
            end
        end
        if now >= (self.m7_fx_at or 0) then
            local x, z = pos(self.inst)
            for d = 4, front, 3 do
                local xx, zz = geo.ray(x, z, angle, d)
                self:FX("vent", xx, zz, d < 8 and 1.7 or 1.9)
            end
        end
    end
    function C:M7Wave(n, now)
        local w = self.waves[n]
        local front = math.min(23, (now - w.born) * 23)
        local previous = w.front or 0
        local ox, oz = self.floor_origin.x, self.floor_origin.z
        for _, v in
            ipairs(
                G.TheSim:FindEntities(
                    ox,
                    0,
                    oz,
                    front + 2,
                    { "_combat" },
                    { "FX", "INLIMBO", "playerghost", "lunar_aligned" }
                )
            )
        do
            if alive(v) then
                local x, z = pos(v)
                local dx, dz = x - ox, z - oz
                local d = math.sqrt(dx * dx + dz * dz)
                local angle = math.atan2(-dz, dx) * 180 / math.pi
                local cold = math.abs((angle - self.cold_angle + 180) % 360 - 180) <= 22
                if not cold and d >= previous - v:GetPhysicsRadius(0) and d <= front + v:GetPhysicsRadius(0) then
                    self:Damage(v, 350, 40, "M7-P3-wave-" .. n)
                end
            end
        end
        if now >= (w.fx_at or 0) then
            w.fx_at = now + 0.18
            local count = math.max(12, math.ceil(2 * math.pi * front / 4))
            for k = 0, count - 1 do
                local angle = k * 360 / count
                if math.abs((angle - self.cold_angle + 180) % 360 - 180) > 22 then
                    local x, z = geo.ray(ox, oz, angle, front)
                    self:FX("cataclysm", x, z, 1.8)
                end
            end
        end
        w.front = front
        if front >= 23 then
            w.done = true
            self:Trace("M7-wave-complete", { wave = n, radius = 23 })
        end
    end
    function C:UpdateM7(dt, t, now)
        local i = self.inst
        if self.phase == "M7-P1-pre" then
            i.Transform:SetRotation(self.base_rot)
            if t >= 1 then
                self:Phase("M7-P1-advance", "asc_mw_m7_advance")
                self:M7MoveStart()
                self.m7_fx_at = 0
                self:Trace("M7-P1-release", { length = 12, jet_length = 7, ray_angles = { -20, 20 }, tokens = 2 })
                i.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
            end
        elseif self.phase == "M7-P1-advance" then
            i.Transform:SetRotation(self.base_rot)
            local pulse = math.min(2, math.floor(t / 0.6) + 1)
            local front = math.min(7, 1.5 + t * 25)
            for _, angle in ipairs({ -20, 20 }) do
                self:M7Jet(self.base_rot + angle, front, 1.8, 60, 20, "M7-P1-" .. pulse, now)
            end
            if now >= self.m7_fx_at then
                self.m7_fx_at = now + 0.15
            end
            if self:M7MoveStep(dt) then
                i:SwitchToEightFaced()
                self:Phase("M7-P2-pre", "asc_mw_m7_turn")
                i.SoundEmitter:KillSound("asc_mw_breath")
                i.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pre_f0")
            end
        elseif self.phase == "M7-P2-pre" then
            i.Transform:SetRotation(geo.turn(i.Transform:GetRotation(), self.base_rot + 90, 180 * dt))
            if t >= 0.5 then
                i.Transform:SetRotation(self.base_rot + 90)
                self:Phase("M7-P2-sweep", "asc_mw_m7_sweep")
                self.m7_fx_at = 0
                self:Trace(
                    "M7-P2-release",
                    { length = 20, passes = 2, world_sweep = { self.base_rot + 45, self.base_rot + 225 } }
                )
                i.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
            end
        elseif self.phase == "M7-P2-sweep" then
            local pass = t < 0.7 and 1 or 2
            local u = math.min(1, (t - (pass - 1) * 0.7) / 0.7)
            if pass == 2 then
                u = 1 - u
            end
            local body = self.base_rot + 90 + 90 * u
            local nozzle = body - 45 + 90 * u
            i.Transform:SetRotation(body)
            self:M7Jet(nozzle, math.min(20, 1.5 + (t - (pass - 1) * 0.7) * 40), 2, 140, 30, "M7-P2-" .. pass, now)
            if now >= self.m7_fx_at then
                self.m7_fx_at = now + 0.15
            end
            if t >= 1.4 then
                self:Phase("M7-P3-pre", "asc_mw_m7_compress")
                i.SoundEmitter:KillSound("asc_mw_breath")
                self:Trace("M7-final-cold-commit", { angle = self.cold_angle, halfangle = 22, radius = 23 })
            end
        elseif self.phase == "M7-P3-pre" then
            i.Transform:SetRotation(geo.turn(i.Transform:GetRotation(), self.base_rot, 180 * dt))
            if t >= 0.9 then
                i.Transform:SetRotation(self.base_rot)
                self:Phase("M7-P3-floor", "asc_mw_m7_floor")
                local x, z = pos(i)
                local ox, oz = geo.ray(x, z, self.base_rot, 3)
                self.floor_origin = { x = ox, z = oz }
                self.waves = {}
                self:Trace(
                    "M7-P3-release",
                    { x = ox, z = oz, radius = 23, waves = 3, cold_angle = self.cold_angle, halfangle = 22 }
                )
            end
        elseif self.phase == "M7-P3-floor" then
            for n, at in ipairs({ 0, 0.6, 1.2 }) do
                if t >= at and not self.waves[n] then
                    self.waves[n] = { born = now }
                    self:Trace("M7-wave-release", { wave = n, x = self.floor_origin.x, z = self.floor_origin.z })
                    if G.ShakeAllCameras then
                        G.ShakeAllCameras(G.CAMERASHAKE.VERTICAL, 0.35, 0.025, 0.6, i, 30)
                    end
                end
                if self.waves[n] and not self.waves[n].done then
                    self:M7Wave(n, now)
                end
            end
            if self.waves[3] and self.waves[3].done then
                self.phase = "M7-tail"
                self.phase_at = now
                self:Trace("M7-danger-finished", { tail_seconds = 0.8 })
            end
        elseif self.phase == "M7-tail" then
            if t >= 0.8 then
                self:Recover("M7-complete", 8)
            end
        end
    end
end
return M
