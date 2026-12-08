local G = rawget(_G, "GLOBAL") or _G
local VERSION = (rawget(G, "ascension_runtime") or {}).VERSION
local Geo = require("ascension.bosses.minotaur.geometry")
local Spikes = require("ascension.bosses.minotaur.spikes")
local Sweep = require("ascension.bosses.minotaur.sweep")
local Guard = require("ascension.bosses.minotaur.shell_guard")
local M = {}
local C = {}
C.__index = C
local PREFIX = "asc_mino_g2_"
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e)
        and e.components.health
        and not e.components.health:IsDead()
        and not e:HasTag("playerghost")
        and not e:HasTag("notarget")
end
local function point(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
-- EntityScript:GetPhysicsRadius reads the native 2.2 query override first.
-- Shoulder and clearance need the real capsule (normally 1.75), not that query.
local function radius(e)
    return e.Physics and e.Physics:GetRadius() or e:GetPhysicsRadius(0.5)
end
function M.owned(inst)
    return inst.sg and inst.sg.currentstate.name:sub(1, #PREFIX) == PREFIX
end
function M.stop(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.components.locomotor:Stop()
    inst.Physics:Stop()
end
function C:Trace(event, data)
    local row = {
        event = event,
        at = G.GetTime(),
        cast = self.seq,
        boss = self.inst.GUID,
        version = VERSION,
        state = self.inst.sg.currentstate.name,
    }
    for k, v in pairs(data or {}) do
        row[k] = v
    end
    print("[ASC_MINO_G2] " .. G.json.encode(row))
end
function C:ClearCue(key)
    local v = self.cues[key]
    if valid(v) then
        v:Remove()
    end
    self.cues[key] = nil
end
-- Conservative live envelope: unknown active solids are blockers too. No

function C:ClearDisk(p, r)
    for x = -r, r, 0.35 do
        for z = -r, r, 0.35 do
            if x * x + z * z <= r * r then
                if
                    not G.TheWorld.Map:IsPassableAtPoint(p.x + x, 0, p.z + z)
                    or G.TheWorld.Map:IsPointNearHole(G.Vector3(p.x + x, 0, p.z + z))
                then
                    return false, "ground"
                end
            end
        end
    end
    for _, v in ipairs(G.TheSim:FindEntities(p.x, 0, p.z, r + 5, nil, { "INLIMBO", "FX", "DECOR" })) do
        if
            v ~= self.inst
            and not v:HasTag("player")
            and not v:HasTag("_inventoryitem")
            and v.Physics
            and v.Physics:IsActive()
        then
            if Geo.distance(point(v), p) < r + radius(v) then
                return false, "solid:" .. tostring(v.GUID)
            end
        end
    end
    return true
end
function C:ClearLeg(a, b, r)
    local n = math.max(1, math.ceil(Geo.distance(a, b) / 0.2))
    for i = 0, n do
        local u = i / n
        local ok, why = self:ClearDisk({ x = a.x + (b.x - a.x) * u, z = a.z + (b.z - a.z) * u }, r)
        if not ok then
            return false, why
        end
    end
    return true
end
function C:Envelope(origin, axis, sigma)
    local gap = axis + math.pi
    -- Two-metre centre corridor plus player radius, along exposed inner half.
    local a = Geo.xy(origin, gap - sigma * 8 * math.pi / 180, 3.8)
    local b = Geo.xy(origin, gap - sigma * 8 * math.pi / 180, 6.2)
    local ok, why = self:ClearLeg(a, b, 1.5)
    if not ok then
        return false, why
    end
    return self:ClearLeg(origin, Geo.xy(origin, gap + sigma * 42 * math.pi / 180, 2.2), radius(self.inst) + 0.1)
end
function C:Eligible()
    local i = self.inst
    local t = i.components.combat.target
    local name = i.sg.currentstate.name
    if i._asc_mino_m7 and (i._asc_mino_m7.active or i._asc_mino_m7:Eligible()) then
        return false
    end
    if
        self.disabled
        or self.active
        or self.m5_pending
        or G.GetTime() < self.ready_at
        or name ~= "idle"
        or not alive(i)
        or i:IsAsleep()
        or not alive(t)
        or not t:HasTag("player")
        or i.components.ascension_boss
        or (i._asc_minotaur and i._asc_minotaur.active)
        or i.sg:HasStateTag("busy")
        or i.sg:HasStateTag("stunned")
        or i.components.timer:TimerExists("endstun")
        or i.components.timer:TimerExists("stunned")
    then
        return false
    end
    local d = Geo.distance(point(i), point(t))
    return d >= 2.3 and d <= 7
end
function C:HoldsQuiet()
    return G.GetTime() < (self.quiet_until or 0) and self.inst.sg.currentstate.name == "idle"
end
function C:Go(state)
    self.inst.sg:GoToState(PREFIX .. state)
end
function C:TryBegin()
    if not self:Eligible() then
        return false
    end
    if self.last_root ~= "C3" and Guard.eligible(self) then
        return Guard.start(self)
    end
    local distance = Geo.distance(point(self.inst), point(self.inst.components.combat.target))
    if self.last_root == "C2" or distance < 2.5 then
        return false
    end
    local o = point(self.inst)
    local t = self.inst.components.combat.target
    local axis = Geo.angle(o, point(t))
    local sigma
    for _, s in ipairs({ 1, -1 }) do
        if self:Envelope(o, axis, s) then
            sigma = s
            break
        end
    end
    if not sigma then
        self.ready_at = G.GetTime() + 2
        self:Trace("decline", { reason = "no-route-envelope" })
        return false
    end
    self.seq = self.seq + 1
    self.active = true
    self.target = t
    self.origin = o
    self.axis = axis
    self.sigma = sigma
    self.gap = axis + math.pi
    self.step_axis = self.gap + sigma * 42 * math.pi / 180
    self.hits = { inner = {}, outer = {}, shoulder = {} }
    self.inner_target_hit = false
    self.committed = false
    self.e22_contact = nil
    self.e22_claim = nil
    Guard.clear(self, "new-C2")
    self.guard = nil
    self.sweep_entry = nil
    self.sampled = false
    self.locked = false
    self.last_root = "C2"
    self.cues = {}
    M.stop(self.inst)
    self.inst.Transform:SetRotation(-axis * 180 / math.pi)
    self:Trace("begin", {
        source = "native-brain-idle",
        target = t.GUID,
        x = o.x,
        z = o.z,
        axis = axis,
        gap = self.gap,
        sigma = sigma,
        capsule_radius = radius(self.inst),
        query_radius = self.inst:GetPhysicsRadius(0),
    })
    if not Spikes.prepare(self) then
        self:Finish("spike-visual-unavailable")
        return false
    end
    self:Go("m4")
    return true
end
function C:Finish(reason)
    if not self.active then
        return
    end
    Guard.clear(self, reason)
    self.active = false
    self.e22_contact = nil
    self.e22_claim = nil
    M.stop(self.inst)
    -- Clear each independent handle even when a removal callback raises.
    local errors = {}
    for _, key in ipairs({ "inner", "outer", "shoulder", "gate", "sweep", "sweep_arc" }) do
        local ok, err = pcall(function()
            self:ClearCue(key)
        end)
        if not ok then
            errors[#errors + 1] = tostring(err)
        end
    end
    for _, err in ipairs(Spikes.clear(self)) do
        errors[#errors + 1] = err
    end
    if not self.committed then
        self.ready_at = math.max(self.ready_at, G.GetTime() + 2)
    end
    local remaining = 0
    for _, v in pairs(self.cues) do
        if valid(v) then
            remaining = remaining + 1
        end
    end
    self:Trace("finish", { reason = reason, cleanup_errors = table.concat(errors, ";"), remaining_cues = remaining })
    if #errors > 0 then
        self.disabled = true
        self:Trace("facility-failure", { reason = "cue-cleanup-exception" })
    end
end
function C:Recover(seconds, reason)
    self.recovery = seconds
    self.reason = reason
    self.e22_contact = nil
    self.e22_claim = nil
    Guard.clear(self, reason)
    local spike_errors = Spikes.clear(self)
    if #spike_errors > 0 then
        self:Finish("cleanup-exception")
        self.disabled = true
        self.inst.sg:GoToState("idle")
        return
    end
    for _, key in ipairs({ "inner", "outer", "shoulder", "gate", "sweep", "sweep_arc" }) do
        local ok = pcall(function()
            self:ClearCue(key)
        end)
        if not ok then
            self:Finish("cleanup-exception")
            self.disabled = true
            self.inst.sg:GoToState("idle")
            return
        end
    end
    self:Trace("recover", { seconds = seconds, reason = reason })
    self:Go("recover")
end
function C:Damage(v, pulse, scale)
    if not self.active or self.hits[pulse][v.GUID] or not alive(v) or not v.components.combat then
        return
    end
    self.hits[pulse][v.GUID] = true
    local hp = v.components.health.currenthealth
    local armour = v.components.inventory and v.components.inventory:GetEquippedItem(G.EQUIPSLOTS.BODY)
    local armour_before = armour and armour.components.armor and armour.components.armor.condition
    local damage = self.inst.components.combat:CalcDamage(v, nil) * scale
    -- Build759423's public wrapper discards the native boolean. Its own
    -- Internal method is the identical settlement path with from_doattack=nil.
    local combat = v.components.combat
    local receive = combat.GetAttacked_Internal or combat.GetAttacked
    local accepted = receive(combat, self.inst, damage, nil, nil, nil, nil) == true
    if pulse == "shoulder" then
        Sweep.contact(self, v, accepted)
    end
    if pulse == "inner" and v == self.target and accepted then
        self.inner_target_hit = true
    end
    self:Trace("damage", {
        pulse = pulse,
        target = v.GUID,
        raw = damage,
        hp_before = hp,
        hp_after = v.components.health.currenthealth,
        armour = armour and armour.prefab,
        armour_before = armour_before,
        armour_after = armour and valid(armour) and armour.components.armor and armour.components.armor.condition or 0,
        armour_broken = armour and not valid(armour) or false,
        accepted = accepted,
        x = point(v).x,
        z = point(v).z,
    })
end
function C:Area(pulse)
    for _, v in
        ipairs(
            G.TheSim:FindEntities(
                self.origin.x,
                0,
                self.origin.z,
                Geo.OUTER_RADIUS + 1,
                { "player" },
                { "playerghost", "INLIMBO" }
            )
        )
    do
        local yes = pulse == "inner" and Geo.inner(self.origin, point(v), radius(v))
            or pulse == "outer" and Geo.outer(self.origin, point(v), radius(v), self.gap)
        if yes then
            self:Damage(v, pulse, pulse == "inner" and 1.35 or 1.65)
        end
    end
end
function C:TickM4(cast, t)
    if not self.active or cast ~= self.seq or self.inst.sg.currentstate.name ~= PREFIX .. "m4" then
        return
    end
    if not alive(self.target) then
        self:Recover(2, "target-invalid")
        return
    end
    Spikes.update(self, t)
    if t >= 1.4 and not self.committed then
        self.committed = true
        self.ready_at = G.GetTime() + 18
        self:Trace("commit", { pulse = "inner" })
    end
    if t >= 1.4 and t <= 1.55 then
        self:Area("inner")
    end
    if t > 1.55 then
        self:ClearCue("inner")
    end
    if t >= 2.2 and t <= 2.5 then
        self:Area("outer")
    end
    if t > 2.5 then
        self:ClearCue("outer")
    end
end
function C:EndM4()
    if not self.active or self.sampled then
        return
    end
    self.sampled = true
    self:ClearCue("inner")
    self:ClearCue("outer")
    self:ClearCue("gate")
    local spike_errors = Spikes.clear(self)
    if #spike_errors > 0 then
        self:Finish("cleanup-exception")
        self.disabled = true
        return
    end
    local allowed = alive(self.target)
        and Geo.edge(self.origin, point(self.target), radius(self.target), self.gap, self.sigma, radius(self.inst))
    local clear = allowed and self:Envelope(point(self.inst), self.axis, self.sigma)
    local target_pos = point(self.target)
    self:Trace("edge-sample", {
        edge = "E21",
        allowed = allowed == true and clear == true,
        target = self.target.GUID,
        player_x = target_pos.x,
        player_z = target_pos.z,
        geometry_allowed = allowed == true,
        path_clear = clear == true,
        reason = not allowed and "target-not-outer-contact-route"
            or not clear and "body-or-inner-route-blocked"
            or "designed-edge",
    })
    if allowed and clear then
        self.step_origin = point(self.inst)
        self:Go("m6_pre")
    else
        self:Recover(self.inner_target_hit and 1 or 2, "E21-not-established")
    end
end
function C:TickPre(cast, t, dt)
    if not self.active or cast ~= self.seq or self.inst.sg.currentstate.name ~= PREFIX .. "m6_pre" then
        return
    end
    if not alive(self.target) then
        self:Recover(1.5, "target-invalid")
        return
    end
    if not self:ClearLeg(self.step_origin, Geo.xy(self.step_origin, self.step_axis, 2.2), radius(self.inst) + 0.1) then
        self:Recover(1.5, "shoulder-blocked")
        return
    end
    if t < 0.9 then
        local now = -self.inst.Transform:GetRotation() * math.pi / 180
        -- Rear gap needs a138deg planted turn.180deg/s reaches commitment
        -- inside existing .9s tracking; pre1.2/last.3 locked remain unchanged.
        local delta = math.max(-math.pi * dt, math.min(math.pi * dt, Geo.wrap(self.step_axis - now)))
        self.inst.Transform:SetRotation(-(now + delta) * 180 / math.pi)
    elseif not self.locked then
        local now = -self.inst.Transform:GetRotation() * math.pi / 180
        if math.abs(Geo.wrap(now - self.step_axis)) > 3 * math.pi / 180 then
            self:Recover(1.5, "body-not-ready")
            return
        end
        self.locked = true
        self:Trace("lock", { axis = self.step_axis })
    end
end
function C:BeginStep()
    if not self.active then
        return
    end
    if not self.locked then
        self:Recover(1.5, "no-direction-commit")
        return
    end
    self.previous = point(self.inst)
    self:Go("m6_step")
end
function C:TickStep(cast, t, dt)
    if not self.active or cast ~= self.seq or self.inst.sg.currentstate.name ~= PREFIX .. "m6_step" then
        return
    end
    if not alive(self.target) then
        self:Recover(1.5, "target-invalid")
        return
    end
    local p = point(self.inst)
    local dest = Geo.xy(self.step_origin, self.step_axis, 2.2)
    local moved = Geo.distance(self.step_origin, p)
    if not self:ClearLeg(p, dest, radius(self.inst) + 0.05) or moved > 2.23 then
        self:Recover(1.5, "step-blocked-or-overrun")
        return
    end
    for _, v in ipairs(G.TheSim:FindEntities(p.x, 0, p.z, 5, { "player" }, { "playerghost", "INLIMBO" })) do
        local q = point(v)
        local dot = (q.x - self.previous.x) * math.cos(self.step_axis)
            + (q.z - self.previous.z) * math.sin(self.step_axis)
        if dot > 0 and Geo.segment(self.previous, p, q) <= radius(self.inst) + radius(v) then
            self:Damage(v, "shoulder", 1.5)
        end
    end
    self.previous = p
    local speed = math.min(4.5, Geo.step_speed(t), math.max(0, (2.2 - moved) / math.max(dt, 1 / 60)))
    self.inst.Physics:SetMotorVelOverride(speed, 0, 0)
end
function C:EndStep()
    if not self.active then
        return
    end
    self:Trace("step-end", {
        distance = Geo.distance(self.step_origin, point(self.inst)),
        contact = self.hits.shoulder[self.target.GUID] == true,
    })
    Sweep.endstep(self)
end
function M.attach(inst)
    if inst._asc_mino_g2 then
        return inst._asc_mino_g2
    end
    local self = setmetatable({ inst = inst, seq = 0, active = false, ready_at = 0, cues = {} }, C)
    inst._asc_mino_g2 = self
    Guard.attach(self)
    inst:ListenForEvent("newstate", function()
        local name = inst.sg.currentstate.name
        Guard.state(self, name)
        if self.active and not M.owned(inst) then
            self:Finish("external-state:" .. name)
        end
        if
            name:sub(1, 13) == "asc_minotaur_"
            or name == "attack"
            or name == "runningattack"
            or name == "stomp"
            or name == "leap_attack_pre"
        then
            self.last_root = nil
        end
        -- Native idle can immediately become run_start within one BT visit.
        -- Admit C3 at that genuine boundary; C2 keeps its accepted BT timing.
        if
            name == "idle"
            and not self.m5_pending
            and self:Eligible()
            and self.last_root ~= "C3"
            and Guard.eligible(self)
        then
            Guard.start(self)
        end
    end)
    inst:ListenForEvent("death", function()
        self.m5_pending = nil
        self:Finish("death")
    end)
    inst:ListenForEvent("onremove", function()
        self.m5_pending = nil
        self:Finish("remove")
    end)
    return self
end
return M
