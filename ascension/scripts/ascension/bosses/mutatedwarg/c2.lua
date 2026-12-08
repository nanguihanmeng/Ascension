-- This draft is not deployed. The complete C2 candidate must be frozen first.
local M = {}
function M.install(C, G, geo)
    local function valid(v)
        return v and v:IsValid()
    end
    local function alive(v)
        return valid(v) and v.components.health and not v.components.health:IsDead()
    end
    local function pos(v)
        local x, _, z = v.Transform:GetWorldPosition()
        return x, z
    end
    function C:PathClear(angle, length)
        local x, z = pos(self.inst)
        local r = self.inst:GetPhysicsRadius(1)
        local ex, ez = geo.ray(x, z, angle, length)
        if not G.TheWorld.Pathfinder:IsClear(x, 0, z, ex, 0, ez, { ignorecreep = true, ignorewalls = false }) then
            return false
        end
        local steps = math.max(1, math.ceil(length / 0.4))
        for n = 0, steps do
            local d = n * length / steps
            local xx, zz = geo.ray(x, z, angle, d)
            for _, side in ipairs({ -r, 0, r }) do
                local sx, sz = geo.ray(xx, zz, angle + 90, side)
                if
                    not G.TheWorld.Map:IsPassableAtPoint(sx, 0, sz)
                    or G.TheWorld.Map:IsPointNearHole(G.Vector3(sx, 0, sz), 0.3)
                then
                    return false
                end
            end
        end
        return true
    end
    function C:MotionStart(speed, length)
        local x, z = pos(self.inst)
        self.motion = {
            x = x,
            z = z,
            start_x = x,
            start_z = z,
            travel = 0,
            length = length,
            speed = speed,
            last_move = G.GetTime(),
            next_heat = 2,
        }
        self.inst.Physics:SetMotorVelOverride(speed, 0, 0)
        self:Trace("motion-start", { x = x, z = z, speed = speed, length = length, rotation = self.rot })
    end
    function C:MotionStep(is5, dt)
        local m = self.motion
        local x, z = pos(self.inst)
        local dx, dz = x - m.x, z - m.z
        local ds = math.sqrt(dx * dx + dz * dz)
        local now = G.GetTime()
        if ds > m.speed * math.max(dt, 0.034) + 0.65 then
            self:Trace("motion-rejected", { reason = "unexpected-position-jump", distance = ds })
            self:Recover("C2-unexpected-motion", 3)
            return false
        end
        local forward = dx * math.cos(self.rot * math.pi / 180) - dz * math.sin(self.rot * math.pi / 180)
        local lateral = math.abs(dx * math.sin(self.rot * math.pi / 180) + dz * math.cos(self.rot * math.pi / 180))
        local total_side = math.abs(
            (x - m.start_x) * math.sin(self.rot * math.pi / 180) + (z - m.start_z) * math.cos(self.rot * math.pi / 180)
        )
        if forward < -0.03 or lateral > 0.12 or total_side > 0.25 then
            self:Trace("motion-rejected", { reason = "off-committed-line", forward = forward, lateral = lateral })
            self:Recover("C2-off-line-motion", 3)
            return false
        end
        self.inst.Transform:SetRotation(self.rot)
        if ds > 0.015 then
            m.travel = m.travel + math.max(0, forward)
            m.last_move = now
            if not is5 then
                for _, v in
                    ipairs(
                        G.TheSim:FindEntities(
                            x,
                            0,
                            z,
                            ds + 3,
                            { "_combat" },
                            { "FX", "INLIMBO", "playerghost", "lunar_aligned" }
                        )
                    )
                do
                    if alive(v) then
                        local px, pz = pos(v)
                        if geo.capsule(px, pz, m.x, m.z, x, z, 1.4 + v:GetPhysicsRadius(0)) then
                            self:Damage(v, 60, 10, "M3-body")
                        end
                    end
                end
                while m.travel >= m.next_heat do
                    local u = ds > 0 and math.max(0, math.min(1, 1 - (m.travel - m.next_heat) / ds)) or 1
                    local hx, hz = m.x + dx * u, m.z + dz * u
                    local v = self:FX("heat", hx, hz, 0.8)
                    if v then
                        self.heat[#self.heat + 1] = { entity = v, cast = self.cast }
                        self:Trace("heat-created", { guid = v.GUID, x = hx, z = hz, actual_travel = m.next_heat })
                    end
                    m.next_heat = m.next_heat + 2
                end
            else
                local front = math.min(6, 1.5 + (now - self.phase_at) * 25)
                if front >= 3 then
                    self:Line(self.rot + 45, front, 1.2, 80, 15, "M5-side", 3)
                end
                if now >= self.next_fx then
                    self.next_fx = now + 0.14
                    for d = 4, front, 2 do
                        local xx, zz = geo.ray(x, z, self.rot + 45, d)
                        self:FX("sweep", xx, zz, d < 6 and 1.7 or 2.0)
                    end
                end
            end
            self:Trace(
                "motion-segment",
                { from_x = m.x, from_z = m.z, x = x, z = z, increment = ds, travel = m.travel }
            )
            m.x, m.z = x, z
        end
        if m.travel >= m.length - 0.08 then
            self.inst.Physics:ClearMotorVelOverride()
            self.inst.Physics:Stop()
            self:Trace("motion-finish", { travel = m.travel, blocked = false, x = x, z = z })
            return true
        end
        if now - m.last_move > 0.2 or not self:PathClear(self.rot, math.min(0.5, m.length - m.travel)) then
            self.inst.Physics:ClearMotorVelOverride()
            self.inst.Physics:Stop()
            self:Trace("motion-finish", { travel = m.travel, blocked = true, x = x, z = z })
            self:Recover("C2-blocked-motion", 3)
            return false
        end
        -- Bound travel by real remaining distance, never set the position.
        self.inst.Physics:SetMotorVelOverride(math.min(m.speed, (m.length - m.travel) / math.max(dt, 0.034)), 0, 0)
        return nil
    end
    function C:BeginM5()
        local tx, tz = pos(self.target)
        local next_rot = self.inst:GetAngleToPoint(tx, 0, tz) - 45
        if
            not self.motion
            or self.motion.travel < 4
            or not geo.allowed("C2", "M3", "M5", self:HeatCount(), 0, false)
            or not self:PathClear(next_rot, 4)
        then
            return self:Recover("E03-real-travel-heat-or-route-rejected", 3)
        end
        local previous_rot = self.rot
        self.rot = next_rot
        self:Trace("E03", {
            previous_rotation = previous_rot,
            locked_target_x = tx,
            locked_target_z = tz,
            sources = self:HeatCount(),
            actual_travel = self.motion.travel,
            rotation = self.rot,
            side_angle = 45,
        })
        self:Phase("M5-pre", "asc_mw_m5_pre")
        self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_pre_f0")
        for _, h in ipairs(self.heat) do
            if valid(h.entity) then
                h.x, h.z = pos(h.entity)
            end
        end
    end
    function C:UpdateC2(dt, t, now)
        if self.phase == "M3-pre" then
            self.inst.Transform:SetRotation(self.rot)
            if t >= 0.9 then
                if not self:PathClear(self.rot, 7) then
                    return self:Recover("M3-path-rejected-before-release", 3)
                end
                self:Phase("M3-dash", "asc_mw_m3_dash")
                self:MotionStart(10, 7)
                self.inst.SoundEmitter:PlaySound(self.inst.sounds.attack)
                self:Trace("M3-release", { length = 7, halfwidth = 1.4, rotation = self.rot })
            end
        elseif self.phase == "M3-dash" then
            local done = self:MotionStep(false, dt)
            if done then
                self:Phase("M3-land", "asc_mw_m3_land")
                G.PlayFootstep(self.inst)
            end
        elseif self.phase == "M3-land" then
            if t >= 8 * G.FRAMES then
                self:BeginM5()
            end
        elseif self.phase == "M5-pre" then
            local x, z = pos(self.inst)
            self.inst.Transform:SetRotation(geo.turn(self.inst.Transform:GetRotation(), self.rot, 180 * dt))
            local mx, mz = geo.ray(x, z, self.inst.Transform:GetRotation() + 45, 3)
            if now >= self.next_fx then
                self.next_fx = now + 0.18
                self:FX("vent", mx, mz, 0.65)
            end
            for _, h in ipairs(self.heat) do
                if valid(h.entity) then
                    local u = math.min(1, t / 0.75)
                    h.entity.Transform:SetPosition(h.x + (mx - h.x) * u, 0, h.z + (mz - h.z) * u)
                    if u >= 1 then
                        h.entity:Remove()
                        self.pressure = self.pressure + 1
                        self:Trace("heat-consumed", { guid = h.entity.GUID, pressure = self.pressure })
                    end
                end
            end
            if t >= 1.2 then
                if self.pressure < 2 or not self:PathClear(self.rot, 4) then
                    return self:Recover("M5-pressure-or-route-rejected", 3)
                end
                self.inst.Transform:SetRotation(self.rot)
                self:Phase("M5-run", "asc_mw_m5_run")
                self:MotionStart(6, 4)
                self.inst.SoundEmitter:PlaySound("rifts3/mutated_varg/blast_lp", "asc_mw_breath")
                self:Trace("M5-release", {
                    length = 6,
                    near_start = 3,
                    halfwidth = 1.2,
                    side_angle = 45,
                    rotation = self.rot,
                    pressure = self.pressure,
                })
                self.pressure = 0
            end
        elseif self.phase == "M5-run" then
            local done = self:MotionStep(true, dt)
            if done then
                self:Phase("M5-post", "asc_mw_m5_post")
                self.inst.SoundEmitter:KillSound("asc_mw_breath")
            end
        elseif self.phase == "M5-post" then
            if t >= 0.3 then
                self:Recover("C2-complete", 3)
            end
        end
    end
end
return M
