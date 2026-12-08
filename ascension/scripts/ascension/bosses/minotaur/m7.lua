local G = rawget(_G, "GLOBAL") or _G
local VERSION = (rawget(G, "ascension_runtime") or {}).VERSION
local Geo = require("ascension.bosses.minotaur.m7_geometry")
local N = require("ascension.bosses.minotaur.ordinary")
local Spectacle = require("ascension.bosses.minotaur.m7_spectacle")
local M = {}
local C = {}
C.__index = C
local PREFIX = "asc_mino_m7_"
local function valid(v)
    return v and v:IsValid()
end
local function alive(v)
    return valid(v)
        and v.components.health
        and not v.components.health:IsDead()
        and not v:HasTag("playerghost")
        and not v:HasTag("notarget")
end
local function pos(v)
    local x, _, z = v.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function rad(v)
    return v.Physics and v.Physics:GetRadius() or 0.5
end
function M.owned(i)
    return i.sg and i.sg.currentstate.name:sub(1, #PREFIX) == PREFIX
end
function C:Trace(event, d)
    local r = {
        event = event,
        at = G.GetTime(),
        boss = self.inst.GUID,
        cast = self.seq,
        phase = self.phase,
        version = VERSION,
    }
    for k, v in pairs(d or {}) do
        r[k] = v
    end
    print("[ASC_MINO_M7] " .. G.json.encode(r))
end
function C:Clear()
    local errors = {}
    for _, v in ipairs(self.fx or {}) do
        if valid(v) then
            local ok, e = pcall(v.Remove, v)
            if not ok then
                errors[#errors + 1] = tostring(e)
            end
        end
    end
    self.fx = {}
    self.plate = nil
    return errors
end
function C:Finish(reason)
    if not self.active then
        return
    end
    self.active = false
    N.stop(self.inst)
    local errors = self:Clear()
    self.last_end = G.GetTime()
    self.retry_at = self.last_end + 2
    local n = self.inst._asc_mino_g2
    if n then
        n.ready_at = math.max(n.ready_at, self.last_end + 0.8)
        n.quiet_until = math.max(n.quiet_until or 0, self.last_end + 0.8)
    end
    self:Trace("finish", {
        reason = reason,
        remaining = #self.fx,
        cleanup_errors = table.concat(errors, ";"),
        used = self.used,
        native_blood_paused = self.native_blood_paused or 0,
    })
    if #errors > 0 then
        self.disabled = true
    end
end
function C:Abort(reason)
    self:Finish(reason)
    if valid(self.inst) and M.owned(self.inst) then
        self.inst.sg:GoToState("idle")
    end
end
function C:ThresholdReady()
    local i = self.inst
    return not self.disabled
        and alive(i)
        and self.used < 2
        and i.components.health:GetPercent() <= (self.used == 0 and 0.55 or 0.20)
        and (self.used == 0 or G.GetTime() - self.last_end >= 90)
end
function C:Eligible()
    local i = self.inst
    local n = i._asc_mino_g2
    local a = i._asc_minotaur
    local t = i.components.combat.target
    if
        self.disabled
        or self.active
        or not alive(i)
        or not alive(t)
        or not t:HasTag("player")
        or i:IsAsleep()
        or i.sg.currentstate.name ~= "idle"
        or i.sg:HasStateTag("busy")
        or i.sg:HasStateTag("stunned")
        or i.components.ascension_boss
        or G.GetTime() < self.retry_at
        or (n and (n.active or n.m5_pending or n:HoldsQuiet()))
        or (a and a.active)
        or i.components.timer:TimerExists("endstun")
        or i.components.timer:TimerExists("stunned")
    then
        return false
    end
    if not self:ThresholdReady() then
        return false
    end
    local p, q = pos(i), pos(t)
    return (q.x - p.x) ^ 2 + (q.z - p.z) ^ 2 <= 100
end
function C:Envelope()
    local n = self.inst._asc_mino_g2
    if not n then
        return false, "no-normal-controller"
    end
    local paths = {
        { { 0, 0 }, { 6, 0 }, rad(self.inst) + 0.1 },
        { { 2, 5 }, { 2, -5 }, 0.65 },
        { { 2, -5 }, { 6, -12 }, 0.65 },
        {
            { 6, -12 },
            { 6, -3 },
            0.65,
        },
    }
    for _, leg in ipairs(paths) do
        local ok, why = n:ClearLeg(Geo.world(self, unpack(leg[1])), Geo.world(self, unpack(leg[2])), leg[3])
        if not ok then
            return false, why
        end
    end
    return n:ClearDisk(Geo.world(self, 6, -12), 1.5)
end
function C:TryBegin()
    if not self:Eligible() then
        return false
    end
    local i = self.inst
    self.origin = pos(i)
    local p = pos(i.components.combat.target)
    self.axis = math.atan2(p.z - self.origin.z, p.x - self.origin.x)
    self.sigma = 1
    local ok, why = self:Envelope()
    if not ok then
        self.sigma = -1
        ok, why = self:Envelope()
    end
    if not ok then
        self.retry_at = G.GetTime() + 2
        self:Trace("decline", { reason = why })
        return false
    end
    self.seq = self.seq + 1
    self.used = self.used + 1
    self.active = true
    self.phase = 1
    self.target = i.components.combat.target
    self.hits = {}
    self.fired = {}
    self.fx = {}
    self.gate = false
    self.right_cue = nil
    self.flash_end = nil
    self.started = G.GetTime()
    self.previous = pos(i)
    self.native_blood_paused = 0
    i.Transform:SetRotation(-self.axis * 180 / math.pi)
    N.stop(i)
    self:Trace("begin", {
        source = "natural-idle-threshold",
        target = self.target.GUID,
        used = self.used,
        axis = self.axis,
        sigma = self.sigma,
        x = self.origin.x,
        z = self.origin.z,
    })
    i.sg:GoToState(PREFIX .. "cast")
    return true
end
local function gear(v, slot)
    local e = v.components.inventory and v.components.inventory:GetEquippedItem(slot)
    return {
        prefab = e and e.prefab or "none",
        condition = e and e.components.armor and e.components.armor.condition or 0,
    }
end
function C:Damage(v, pulse, raw)
    if not self.active or not alive(v) or not v.components.combat then
        return
    end
    self.hits[pulse] = self.hits[pulse] or {}
    if self.hits[pulse][v.GUID] then
        return
    end
    self.hits[pulse][v.GUID] = true
    local hat = v.components.inventory and v.components.inventory:GetEquippedItem(G.EQUIPSLOTS.HEAD)
    local before = {
        hp = v.components.health.currenthealth,
        body = gear(v, G.EQUIPSLOTS.BODY),
        head = gear(v, G.EQUIPSLOTS.HEAD),
        shield = hat and hat:HasTag("forcefield") or false,
    }
    local combat = v.components.combat
    local accepted = (combat.GetAttacked_Internal or combat.GetAttacked)(combat, self.inst, raw, nil, nil, nil, nil)
        == true
    self:Trace("damage", {
        pulse = pulse,
        target = v.GUID,
        raw = raw,
        accepted = accepted,
        before = before,
        after = {
            hp = v.components.health.currenthealth,
            body = gear(v, G.EQUIPSLOTS.BODY),
            head = gear(v, G.EQUIPSLOTS.HEAD),
            shield = valid(hat) and hat:HasTag("forcefield") or false,
            dead = v.components.health:IsDead(),
        },
        x = pos(v).x,
        z = pos(v).z,
    })
end
function C:FX(x, z, kind)
    local v = G.SpawnPrefab(kind or "asc_mino_m7_stone_fx")
    if not v then
        return nil
    end
    local p = Geo.world(self, x, z)
    v.Transform:SetPosition(p.x, 0, p.z)
    v._asc_m7_owner = self.inst.GUID
    v._asc_m7_cast = self.seq
    v._asc_m7_phase = self.phase
    self.fx[#self.fx + 1] = v
    return v
end
function C:Show(shape, active)
    if valid(self.plate) then
        self.plate:Remove()
    end
    local v = self:FX(0, 0, "asc_mino_m7_plate_fx")
    if not v then
        self:Abort("missing-plate-prefab")
        return
    end
    self.plate = v
    v.Transform:SetRotation(-self.axis * 180 / math.pi)
    v.Transform:SetScale(1, 1, self.sigma)
    v.AnimState:PlayAnimation("asc_mino_m7_" .. shape, true)
    v.AnimState:SetMultColour(
        active and 0.85 or 0.45,
        active and 0.48 or 0.32,
        active and 0.18 or 0.18,
        active and 0.72 or 0.32
    )
end
function C:Pulse(id, raw, shape)
    if not self.active or self.fired[id] then
        return
    end
    self.fired[id] = true
    self:Show(shape, true)
    if not self.active then
        return
    end
    self.flash_end = G.GetTime() + 0.35
    self.flash_shape = shape
    local count = 0
    -- Bounded cast-owned visual field. Empty reliefs match the damage geometry.
    local extent = self.phase == 4 and 33 or self.phase == 3 and ({ 4, 9, 11 })[tonumber(id:sub(-1))] or 18
    for n = 1, self.phase == 4 and 100 or 48 do
        local r = extent * math.sqrt((n - 0.5) / (self.phase == 4 and 100 or 48))
        local a = n * 2.3999632297287
        local x, z = (self.phase == 3 and 6 or 0) + r * math.cos(a), r * math.sin(a)
        if Geo.danger(self, Geo.world(self, x, z), 0, id) and Spectacle.safe_visual(self, x, z, 1.7) then
            local v = self:FX(x, z)
            if v then
                v.AnimState:PlayAnimation("asc_mino_g2_spike_outer")
                count = count + 1
            end
        end
    end
    Spectacle.pulse(self, id)
    self.inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/bite")
    self:Trace(
        "release",
        { pulse = id, raw = raw, visual_stones = count, gate = self.gate, x = pos(self.inst).x, z = pos(self.inst).z }
    )
    for _, v in
        ipairs(G.TheSim:FindEntities(self.origin.x, 0, self.origin.z, 35, { "player" }, { "playerghost", "INLIMBO" }))
    do
        if Geo.danger(self, pos(v), rad(v), id) then
            self:Damage(v, id, raw)
        end
    end
end
function C:SetPhase(p, clip, shape)
    local errors = self:Clear()
    if #errors > 0 then
        self:Abort("phase-cleanup-error")
        return
    end
    self.phase = p
    self.flash_end = nil
    N.stop(self.inst)
    self.inst.AnimState:PlayAnimation("asc_mino_m7_" .. clip)
    if self.inst.AnimState:GetCurrentAnimationLength() <= 0 then
        self:Abort("missing-body:" .. clip)
        return
    end
    self:Show(shape, false)
    self.inst.SoundEmitter:PlaySound("ancientguardian_rework/minotaur2/scuff")
    if p == 1 then
        self:Support("relief_left")
    elseif p >= 3 then
        self:Support("support")
    end
    Spectacle.phase(self)
    self:Trace("phase", { phase = p, shape = shape })
end
function C:Support(shape)
    local support = self:FX(0, 0, "asc_mino_m7_plate_fx")
    if not support then
        self:Abort("missing-support")
        return
    end
    support.Transform:SetRotation(-self.axis * 180 / math.pi)
    support.Transform:SetScale(1, 1, self.sigma)
    support.AnimState:PlayAnimation("asc_mino_m7_" .. shape, true)
    support.AnimState:SetMultColour(0.55, 0.85, 1, 0.95)
    support.AnimState:SetLightOverride(1)
end
function C:Tick(t, dt)
    if not self.active then
        return
    end
    if not alive(self.inst) or not alive(self.target) then
        self:Abort("target-or-boss-invalid")
        return
    end
    Spectacle.tick(self, t)
    if self.flash_end and G.GetTime() >= self.flash_end then
        self.flash_end = nil
        self:Show(self.flash_shape, false)
    end
    local phase = t < 4.8 and 1 or t < 10.6 and 2 or t < 16.4 and 3 or 4
    if phase ~= self.phase then
        if phase == 3 then
            local x, z = Geo.localpoint(self, pos(self.inst))
            if math.abs(x - 6) > 0.3 or math.abs(z) > 0.3 then
                self:Abort("plough-not-complete")
                return
            end
        end
        self:SetPhase(
            phase,
            ({ "load", "plough", "brake", "collapse" })[phase],
            ({ "left", "bridge", "center4", "final" })[phase]
        )
        if not self.active then
            return
        end
    end
    if phase == 1 then
        if t >= 3 then
            self:Pulse("p1a", 180, "left")
        end
        if t >= 4.3 then
            self:Pulse("p1b", 180, "left")
        end
    elseif phase == 2 then
        local u = t - 4.8
        local x, z = Geo.localpoint(self, pos(self.inst))
        -- Native player contact can consume part of the eased6m plough.
        -- Complete its real remaining displacement with a slow planted
        -- follow-through inside the original phase; never teleport or abort
        -- the whole catastrophe merely because an inert target stood ahead.
        local settling = u >= 3 and u < 5.5 and x < 5.99
        if u >= 1 and u < 3 or settling then
            local dest = Geo.world(self, 6, 0)
            local n = self.inst._asc_mino_g2
            local clear, why = n:ClearLeg(pos(self.inst), dest, rad(self.inst) + 0.05)
            if not clear or math.abs(z) > 0.25 then
                self:Trace("plough-obstruction", { reason = why or "off-axis", x = x, z = z })
                self:Abort("plough-blocked")
                return
            end
            local elapsed = u - 1
            local desired = settling and 1.2 or 18 * (elapsed / 2) * (1 - elapsed / 2)
            local v = math.min(4.5, desired, math.max(0, (6 - x) / math.max(dt, 1 / 60)))
            self.inst.Physics:SetMotorVelOverride(v, 0, 0)
            local q = pos(self.inst)
            local GeoN = require("ascension.bosses.minotaur.geometry")
            for _, target in ipairs(G.TheSim:FindEntities(q.x, 0, q.z, 5, { "player" }, { "playerghost", "INLIMBO" })) do
                local a, b = pos(target), self.previous
                if
                    (a.x - b.x) * math.cos(self.axis) + (a.z - b.z) * math.sin(self.axis) > 0
                    and GeoN.segment(b, q, a) <= rad(self.inst) + rad(target)
                then
                    self:Damage(target, "body", 300)
                end
            end
            self.previous = q
        else
            N.stop(self.inst)
        end
        if not self.gate and x >= 4.5 then
            self.gate = true
            self:Trace("gate-open", { body_x = x })
            self:Show("bridge", false)
            self:Support("relief_right")
        end
        if u >= 3.2 and not self.gate then
            self:Abort("body-gate-closed")
            return
        end
        if u >= 3.2 then
            self:Pulse("p2a", 240, "bridge")
        end
        if u >= 3.6 and not self.right_cue then
            self.right_cue = true
            self.flash_end = nil
            self:Show("right", false)
        end
        if u >= 5.2 then
            self:Pulse("p2b", 240, "right")
        end
    elseif phase == 3 then
        local u = t - 10.6
        for n, at in ipairs({ 1.2, 3.2, 5.2 }) do
            if u >= at then
                self:Pulse("p3" .. n, 320, "center" .. ({ 4, 9, 11 })[n])
            end
            if n < 3 and u >= at + 0.4 and not self.fired["cue" .. n] then
                self.fired["cue" .. n] = true
                self.flash_end = nil
                self:Show("center" .. ({ 9, 11 })[n], false)
            end
        end
    else
        local u = t - 16.4
        if u >= 1.6 then
            self:Pulse("p4a", 12000, "final")
        end
        if u >= 5.85 then
            self:Pulse("p4b", 12000, "final")
        end
        if t >= 22.5 then
            self:Clear()
            N.stop(self.inst)
            self:Trace("recover", { seconds = 8, damage_closed = true })
            self.inst.sg:GoToState(PREFIX .. "recover")
        end
    end
end
function M.attach(i)
    if i._asc_mino_m7 then
        return i._asc_mino_m7
    end
    local c = setmetatable({ inst = i, seq = 0, used = 0, last_end = -1000, retry_at = 0, fx = {} }, C)
    i._asc_mino_m7 = c
    -- Native low-health blood creates independent attacking/solid tentacles.
    -- The public per-instance entry is paused while M7 is queued or owns combat,
    -- including recovery; normal active chains/reward windows still finish.
    -- No task/brain/global SpawnPrefab is replaced.
    -- Original ordinary blood generation resumes after the handoff. Existing
    -- environmental entities are never removed or weakened.
    local blood = i.SpawnBigBloodDrop
    if blood then
        i.SpawnBigBloodDrop = function(inst, ...)
            local target = inst.components.combat.target
            local queued = c:ThresholdReady() and alive(target) and target:HasTag("player")
            if c.active or queued or (c.used > 0 and not alive(inst)) then
                c.native_blood_paused = (c.native_blood_paused or 0) + 1
                if c.native_blood_paused == 1 then
                    c:Trace("native-blood-paused", { scope = "queued-or-exclusive-M7-new-blood-only" })
                end
                return
            end
            return blood(inst, ...)
        end
    end
    i:ListenForEvent("newstate", function()
        if c.active and not M.owned(i) then
            c:Finish("external-state:" .. i.sg.currentstate.name)
        end
        if i.sg.currentstate.name == "idle" then
            c:TryBegin()
        end
    end)
    i:ListenForEvent("death", function()
        c:Finish("death")
    end)
    i:ListenForEvent("onremove", function()
        c:Finish("remove")
    end)
    local save, load = i.OnSave, i.OnLoad
    i.OnSave = function(inst, data, ...)
        data.asc_m7_used = c.used
        data.asc_m7_remaining = c.active and 90 or math.max(0, 90 - (G.GetTime() - c.last_end))
        if save then
            return save(inst, data, ...)
        end
    end
    i.OnLoad = function(inst, data, ...)
        if data then
            c.used = data.asc_m7_used or 0
            c.last_end = G.GetTime() - 90 + (data.asc_m7_remaining or 0)
        end
        if load then
            return load(inst, data, ...)
        end
    end
    return c
end
return M
