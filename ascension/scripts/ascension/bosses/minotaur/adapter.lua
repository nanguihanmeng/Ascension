local G = rawget(_G, "GLOBAL") or _G
local VERSION = (rawget(G, "ascension_runtime") or {}).VERSION
local Config = require("ascension.bosses.minotaur.config")
local Ledger = require("ascension.bosses.minotaur.ledger")
local Layout = require("ascension.bosses.minotaur.layout")
local M = {}
local C = {}
C.__index = C
local PREFIX = "asc_minotaur_"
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
    local x, y, z = e.Transform:GetWorldPosition()
    return { x = x, y = y, z = z }
end
local function remove(e)
    if valid(e) then
        e:Remove()
    end
end
local function owned(inst)
    return inst.sg and inst.sg.currentstate and inst.sg.currentstate.name:sub(1, #PREFIX) == PREFIX
end
local function direction(a, b)
    local dx, dz = b.x - a.x, b.z - a.z
    local n = math.sqrt(dx * dx + dz * dz)
    if n < 0.01 then
        return nil
    end
    return { dx = dx / n, dz = dz / n }
end
local function ground(x, z)
    return G.TheWorld.Map:IsPassableAtPoint(x, 0, z) and not G.TheWorld.Map:IsPointNearHole(G.Vector3(x, 0, z))
end
local function stop(inst)
    inst.Physics:ClearMotorVelOverride()
    inst.components.locomotor:Stop()
    inst.Physics:Stop()
end
function C:Trace(event, data)
    local inst = self.inst
    local hp = inst.components.health
    local r = {
        event = event,
        at = G.GetTime(),
        seq = self.seq or 0,
        boss = inst.GUID,
        state = inst.sg and inst.sg.currentstate and inst.sg.currentstate.name or "removed",
        hp = hp and hp.currenthealth,
        version = VERSION,
    }
    if valid(inst) then
        local p = point(inst)
        r.x = p.x
        r.z = p.z
        r.rotation = inst.Transform:GetRotation()
    end
    for k, v in pairs(data or {}) do
        r[k] = v
    end
    self.history[#self.history + 1] = r
    if #self.history > 160 then
        table.remove(self.history, 1)
    end
    print("[ASC_MINOTAUR] " .. G.json.encode(r))
end
function C:Go(name)
    self.internal = true
    self.inst.sg:GoToState(PREFIX .. name)
    self.internal = false
end
function C:Face(aim)
    self.inst.Transform:SetRotation(-math.atan2(aim.dz, aim.dx) * 180 / math.pi)
end
function C:StoneValid()
    return self.all_landed
        and valid(self.stone)
        and not self.stone._broken
        and self.stone._landed
        and self.stone:HasTag("charge_barrier")
        and self.stone.components.workable:CanBeWorked()
end
function C:ClearGroup(clear_real)
    for _, v in ipairs(self.group or {}) do
        if clear_real or v ~= self.stone then
            remove(v)
        end
    end
end
function C:Finish(reason, clear_stone)
    if not self.active then
        return
    end
    local seq = self.seq
    self.active = false
    stop(self.inst)
    remove(self.line)
    self.line = nil
    -- Throwing an object is not permission to retain it after an aborted edge.
    -- Only a committed M1 may leave its physical stone for native collision/TTL.
    self:ClearGroup(clear_stone or not self.committed)
    self.ledger:Finish(seq, reason)
    self.cooldown = G.GetTime() + Config.cooldown
    self.inst:RestartBrain("asc_minotaur_chain")
    self:Trace("finish", {
        reason = reason,
        clear_stone = clear_stone == true,
        native_stun_remaining = self.inst.components.timer:GetTimeLeft("endstun") or 0,
    })
end
function C:Abort(reason)
    if not self.active then
        return
    end
    self:Trace("abort", { reason = reason })
    self.abort_reason = reason
    self:Go("recover")
end
function C:TryBegin()
    local inst = self.inst
    local t = inst.components.combat.target
    if inst._asc_mino_m7 and (inst._asc_mino_m7.active or inst._asc_mino_m7:Eligible()) then
        return false
    end
    if
        self.active
        or self.disabled
        or G.GetTime() < self.cooldown
        or not alive(inst)
        or inst:IsAsleep()
        or not alive(t)
        or not t:HasTag("player")
        or inst.components.ascension_boss
        or inst.sg:HasStateTag("stunned")
        or inst.components.timer:TimerExists("endstun")
    then
        return false
    end
    local a, b = point(inst), point(t)
    local dist = inst:GetDistanceSqToInst(t)
    if dist < 7 * 7 or dist > 14 * 14 then
        return false
    end
    local aim = direction(a, b)
    if not aim then
        return false
    end
    local real_slot = math.random(3)
    local slots = Layout.make(a, aim, real_slot)
    for _, p in ipairs(slots) do
        for _, v in ipairs({ { 0, 0 }, { 1.2, 0 }, { -1.2, 0 }, { 0, 1.2 }, { 0, -1.2 } }) do
            if not ground(p.x + v[1], p.z + v[2]) then
                return false
            end
        end
    end
    if valid(self.stone) then
        return false
    end
    local seq = self.ledger:Begin(t.GUID)
    if not seq then
        return false
    end
    self.seq = seq
    self.active = true
    self.target = t
    self.origin = a
    self.initial_aim = aim
    self.slots = slots
    self.real_slot = real_slot
    self.group = {}
    self.all_landed = false
    self.released = false
    self.committed = false
    self.locked = false
    self.abort_reason = nil
    self.hit = {}
    self.flight_error = nil
    inst:StopBrain("asc_minotaur_chain")
    stop(inst)
    self:Face(aim)
    for _, p in ipairs(slots) do
        p.entity = G.SpawnPrefab(p.real and "asc_minotaur_stone" or "asc_minotaur_decoy")
        if not p.entity then
            self:Finish("group-spawn-failed", true)
            return false
        end
        self.group[#self.group + 1] = p.entity
        p.entity.Transform:SetPosition(
            a.x + aim.dx * 2.2 + aim.dz * (p.slot - 2) * 1.1,
            0.1,
            a.z + aim.dz * 2.2 - aim.dx * (p.slot - 2) * 1.1
        )
        if p.real then
            self.stone = p.entity
        end
    end
    local stone = self.stone
    self.ledger:Register(seq, stone.GUID)
    stone.Transform:SetPosition(a.x + aim.dx * 2.2, 0.1, a.z + aim.dz * 2.2)
    stone:ListenForEvent("asc_stone_broken", function(_, data)
        self.ledger:Destroy(seq, stone.GUID)
        self:Trace("stone-broken", { seq = seq, stone = stone.GUID, worker = data.worker and data.worker.GUID or 0 })
    end)
    stone:ListenForEvent("onremove", function()
        self.ledger:Destroy(seq, stone.GUID)
        self:Trace("stone-removed", { seq = seq, stone = stone.GUID })
    end)
    for _, p in ipairs(slots) do
        p.warning = G.SpawnPrefab("asc_minotaur_warning")
        if p.warning then
            p.warning.Transform:SetPosition(p.x, 0.025, p.z)
            self.group[#self.group + 1] = p.warning
        end
    end
    self:Trace("begin", {
        source = "native-run-start",
        target = t.GUID,
        stone = stone.GUID,
        landing_x = slots[real_slot].x,
        landing_z = slots[real_slot].z,
        real_slot = real_slot,
    })
    self:Go("place")
    return true
end
function C:LiftUpdate()
    stop(self.inst)
    if not self.released and not alive(self.target) then
        self:Abort("target-invalid-before-release")
        return
    end
    if not self.released then
        local u = math.min(1, self.inst.sg.timeinstate / (Config.lift_release_frame / 30))
        local a = self.origin
        local v = self.initial_aim
        for i, p in ipairs(self.slots) do
            if valid(p.entity) then
                local side = (i - 2) * 1.1
                p.entity.Transform:SetPosition(
                    a.x + v.dx * 2.2 + v.dz * side,
                    0.1 + 2.2 * u * u,
                    a.z + v.dz * 2.2 - v.dx * side
                )
            end
        end
    end
end
function C:Throw()
    if not self.active or not alive(self.target) or not valid(self.stone) then
        self:Abort("throw-gate-failed")
        return
    end
    self.released = true
    local started = G.GetTime()
    local seq = self.seq
    self:Trace("identity-revealed", { real_slot = self.real_slot, signal = "filled vs hollow imprint at fan release" })
    for _, p in ipairs(self.slots) do
        local stone = p.entity
        local from = point(stone)
        if stone.Reveal then
            stone:Reveal()
        end
        if valid(p.warning) then
            p.warning.AnimState:SetBank("asc_minotaur_warning")
            p.warning.AnimState:SetBuild("asc_minotaur_warning")
            p.warning.AnimState:SetOrientation(G.ANIM_ORIENTATION.OnGround)
            p.warning.AnimState:PlayAnimation(
                p.real and "asc_minotaur_warning_identity_real" or "asc_minotaur_warning_identity_fake",
                true
            )
            p.warning.AnimState:SetMultColour(0.95, 0.84, 0.35, 1)
            -- These are public choice glyphs, not the damage footprint.
            -- Draw above foliage; terrain and every collision remain intact.
            p.warning.AnimState:SetLayer(G.LAYER_WORLD)
            p.warning.AnimState:SetSortOrder(10)
            p.warning.Transform:SetPosition(p.marker_x, 0.035, p.marker_z)
        end
        self:Trace(
            "stone-released",
            { slot = p.slot, real = p.real, stone = stone.GUID, landing_x = p.x, landing_z = p.z }
        )
        local task
        task = stone:DoPeriodicTask(G.FRAMES, function()
            if not self.active or self.seq ~= seq then
                task:Cancel()
                return
            end
            local u = math.min(1, (G.GetTime() - started) / Config.flight_seconds)
            stone.Transform:SetPosition(
                from.x + (p.x - from.x) * u,
                from.y * (1 - u) + 2.1 * 4 * u * (1 - u),
                from.z + (p.z - from.z) * u
            )
            if u >= 1 then
                task:Cancel()
                if p.real then
                    for _, v in
                        ipairs(G.TheSim:FindEntities(p.x, 0, p.z, 1.3, { "player" }, { "playerghost", "INLIMBO" }))
                    do
                        if alive(v) then
                            self.flight_error = "landing-occupied"
                            remove(stone)
                            return
                        end
                    end
                end
                if not ground(p.x, p.z) then
                    self.flight_error = "landing-ground-invalid"
                    remove(stone)
                    return
                end
                stone.Transform:SetPosition(p.x, 0, p.z)
                stone:SetLanded()
                if p.real then
                    self.ledger:Land(seq, stone.GUID)
                end
                self:Trace("stone-landed", { slot = p.slot, real = p.real, stone = stone.GUID, x = p.x, z = p.z })
                local all = true
                for _, v in ipairs(self.slots) do
                    if not valid(v.entity) or not v.entity._landed then
                        all = false
                    end
                end
                self.all_landed = all
            end
        end)
    end
end
function C:PrepareFacing()
    if not alive(self.target) then
        self:Abort("target-invalid-before-lock")
        return
    end
    local a = point(self.inst)
    local d = direction(a, point(self.target))
    if not d then
        return
    end
    local desired = -math.atan2(d.dz, d.dx) * 180 / math.pi
    local current = self.inst.Transform:GetRotation()
    local change = (desired - current + 180) % 360 - 180
    self.inst.Transform:SetRotation(current + math.max(-3, math.min(3, change)))
end
function C:Connect()
    if not self.active then
        return
    end
    if not self:StoneValid() or not alive(self.target) then
        self:Abort("E01-resource-or-target-invalid")
        return
    end
    local ok, why = self.ledger:CanConnect(self.seq, self.stone.GUID, true)
    if not ok then
        self:Abort("E01-" .. tostring(why))
        return
    end
    self:Trace("edge-eligible", { edge = "E01", stone = self.stone.GUID, target = self.target.GUID })
    self:Go("charge_pre")
end
function C:Lock()
    if not self.active or not self:StoneValid() or not alive(self.target) then
        self:Abort("lock-gate-failed")
        return
    end
    local a = point(self.inst)
    self.aim = direction(a, point(self.target))
    if not self.aim then
        self:Abort("lock-degenerate")
        return
    end
    self.locked = true
    self.charge_origin = a
    self:Face(self.aim)
    -- User removes all damage-range outlines. Native body aim remains;
    -- three-stone identity imprints are not damage-range warnings.
    self:Trace("locked", {
        dx = self.aim.dx,
        dz = self.aim.dz,
        target = self.target.GUID,
        max_distance = Config.max_distance,
        danger_radius = Config.body_radius + Config.player_radius,
    })
end
function C:Charge()
    if not self.active or not self.locked or not self:StoneValid() or not alive(self.target) then
        self:Abort("charge-release-gate-failed")
        return
    end
    local ok, why = self.ledger:Commit(self.seq, self.stone.GUID, true)
    if not ok then
        self:Abort("commit-" .. tostring(why))
        return
    end
    self.committed = true
    self.inst.chargecount = 0
    self.previous = point(self.inst)
    self.travel = 0
    self:Trace("charge-released", { stone = self.stone.GUID, target = self.target.GUID })
    self:Go("charge")
end
local function segment_distance(p, a, b)
    local dx, dz = b.x - a.x, b.z - a.z
    local sq = dx * dx + dz * dz
    local u = sq > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / sq)) or 0
    local x, z = p.x - (a.x + u * dx), p.z - (a.z + u * dz)
    return x * x + z * z
end
function C:MoveCharge()
    if not self.active then
        return
    end
    local inst = self.inst
    local a = point(inst)
    local t = inst.sg.timeinstate
    local last = self.previous or a
    local step = math.sqrt((a.x - last.x) ^ 2 + (a.z - last.z) ^ 2)
    self.travel = self.travel + step
    inst.chargecount = t
    self:Face(self.aim)
    local speed = math.min(
        G.TUNING.MINOTAUR_RUN_SPEED * math.min(1, t / Config.accelerate_seconds),
        math.max(0, Config.max_distance - self.travel) / G.FRAMES
    )
    inst.Physics:SetMotorVelOverride(speed, 0, 0)
    for _, v in ipairs(G.TheSim:FindEntities(a.x, 0, a.z, 5, { "player" }, { "playerghost", "INLIMBO" })) do
        local radius = Config.body_radius + (v:GetPhysicsRadius(0) or Config.player_radius)
        if alive(v) and not self.hit[v.GUID] and segment_distance(point(v), last, a) <= radius * radius then
            self.hit[v.GUID] = true
            local before = v.components.health.currenthealth
            inst.components.combat:DoAttack(v)
            self:Trace(
                "contact-damage",
                { target = v.GUID, before = before, after = v.components.health.currenthealth }
            )
        end
    end
    for _, p in ipairs(self.slots or {}) do
        if
            not p.real
            and valid(p.entity)
            and p.entity._landed
            and Layout.segment_distance_sq(p, last, a) <= (Config.body_radius + Config.stone_radius) ^ 2
        then
            self:Trace(
                "decoy-passed",
                { slot = p.slot, stone = p.entity.GUID, locked_dx = self.aim.dx, locked_dz = self.aim.dz }
            )
            remove(p.entity)
            remove(p.warning)
        end
    end
    self.previous = a
    if self.travel >= Config.max_distance - 0.01 or t >= Config.max_charge_seconds then
        self:Trace("charge-miss-ended", { travel = self.travel })
        self:Go("brake")
    elseif t > 0.65 and step < 0.002 then
        self:Trace("physical-block-without-native-stun", { travel = self.travel })
        self:Go("brake")
    end
end
function C:StateChanged()
    if self.active and not self.internal and not owned(self.inst) then
        local name = self.inst.sg.currentstate.name
        self:Trace("native-or-interrupt", { next_state = name })
        self:Finish("native-state:" .. name, name == "death")
    end
end
function M.attach(inst)
    if inst._asc_minotaur then
        return inst._asc_minotaur
    end
    local c =
        setmetatable({ inst = inst, ledger = Ledger.new(), history = {}, seq = 0, cooldown = 0, active = false }, C)
    inst._asc_minotaur = c
    inst:ListenForEvent("newstate", function()
        c:StateChanged()
    end)
    inst:ListenForEvent("collision_stun", function(_, data)
        c:Trace("native-collision", {
            light_stun = data and data.light_stun == true,
            land_stun = data and data.land_stun == true,
            chargecount = inst.chargecount,
            stun_remaining = inst.components.timer:GetTimeLeft("endstun") or 0,
        })
    end)
    inst:ListenForEvent("death", function()
        c:Finish("death", true)
        c:ClearGroup(true)
        remove(c.stone)
        remove(c.line)
    end)
    inst:ListenForEvent("onremove", function()
        c:Finish("removed", true)
        c:ClearGroup(true)
        remove(c.stone)
        remove(c.line)
    end)
    c:Trace("attached", { auto = true, native_brain_preserved = true })
    return c
end
M.stop = stop
M.owned = owned
return M
