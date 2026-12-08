local G = rawget(_G, "GLOBAL") or _G
local Logic = require("ascension.bosses.deerclops.logic")
local Plan = require("ascension.bosses.deerclops.split_ice_geometry")
local P = require("ascension.bosses.deerclops.presentation")
local Balance = require("ascension.bosses.deerclops.balance")
local M = {}
local C = {}
C.__index = C
local function now()
    return G.GetTime()
end
local function valid(e)
    return e and e:IsValid()
end
local function xy(e)
    if not valid(e) then
        return nil
    end
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead() and not e:HasTag("playerghost")
end
local function distance(a, b)
    local x, z = a.x - b.x, a.z - b.z
    return math.sqrt(x * x + z * z)
end
function C:Trace(event, data)
    local r = {
        event = event,
        at = now(),
        state = self.inst.sg and self.inst.sg.currentstate and self.inst.sg.currentstate.name or "removed",
        boss_hp = self.inst.components.health.currenthealth,
    }
    for k, v in pairs(data or {}) do
        r[k] = v
    end
    self.history[#self.history + 1] = r
    if #self.history > 128 then
        table.remove(self.history, 1)
    end
end
function C:Target()
    local t = self.inst.components.combat.target
    return alive(t) and t:HasTag("player") and t or nil
end
function C:Reserve()
    if self.reserved ~= nil then
        return
    end
    self.reserved = self.inst.components.combat.canattack
    self.inst.components.combat.canattack = false
end
function C:Release()
    if self.reserved ~= nil and self.inst.components.combat.canattack == false then
        self.inst.components.combat.canattack = self.reserved
    end
    self.reserved = nil
end
function C:Face(aim)
    self.inst.Transform:SetRotation(-math.atan2(aim.dz, aim.dx) * 180 / math.pi)
end
function C:Start()
    if self.ordinary_enabled == false or self.disabled or not alive(self.inst) or self.inst:IsAsleep() then
        return false
    end
    local sg = self.inst.sg
    if not sg:HasStateTag("idle") or sg:HasStateTag("busy") then
        return false
    end
    local t = self:Target()
    local origin = xy(self.inst)
    local target = xy(t)
    if not target or distance(origin, target) > 11 or distance(origin, target) < 0.6 then
        return false
    end
    if not self.logic:begin(now(), origin, target) then
        return false
    end
    self.target = t
    self.origin = origin
    self.locked = false
    self:Reserve()
    self:Trace("begin", { reason = "natural" })
    local M6 = require("ascension.bosses.deerclops.m6")
    local special_allowed = (self.special_streak or 0) < 2
    if special_allowed and M6.eligible(self, origin, target) then
        self.special_streak = (self.special_streak or 0) + 1
        self:Trace("root-selection", { chain = "C4", special_streak = self.special_streak })
        M6.start(self)
        return true
    end
    local C3 = require("ascension.bosses.deerclops.c3")
    local aim, side = C3.eligible(self, origin, target)
    if aim and special_allowed then
        self.special_streak = (self.special_streak or 0) + 1
        self:Trace("root-selection", { chain = "C3", special_streak = self.special_streak })
        C3.start(self, origin, aim, side)
        return true
    end
    self:Trace("root-selection", {
        chain = "C1/C2",
        special_streak = self.special_streak or 0,
        reason = special_allowed and "legacy-eligible" or "after-two-special-roots",
    })
    self.special_streak = 0
    self.last_chain = "C1/C2"
    self:Face(self.logic.aim)
    P.go(self, "opening")
    return true
end
function C:AimOpening()
    if self.locked then
        return
    end
    local t = xy(self.target)
    if t then
        self.inst:ForceFacePoint(t.x, 0, t.z)
    end
end
function C:OpeningGeometry()
    return Plan.opening(self.origin, self.logic.aim)
end
function C:Warn(name, g)
    self:ClearWarning(name)
    self.warnings[name] = P.warning(g)
    self:Trace("warning", { id = tostring(name) })
end
function C:ClearWarning(name)
    P.clear(self.warnings[name])
    self.warnings[name] = nil
end
function C:ClearPreviews()
    self:ClearWarning("opening")
    for i = 1, 3 do
        self:ClearWarning("band" .. i)
    end
end

-- including timeline callbacks, so a last-moment death cannot release a band.
function C:KeepTarget()
    if alive(self.target) then
        return true
    end
    if self.logic:lose_target() then
        self:ClearPreviews()
        self:Trace("target-invalid", { reason = "original-target-invalid" })
        P.go(self, "recovery")
    end
    return false
end
function C:LockOpening()
    if not self:KeepTarget() then
        return
    end
    self.locked = true
    self.logic:lock(xy(self.target))
    self:Face(self.logic.aim)
    self:Warn("opening", self:OpeningGeometry())
    self:Trace("direction-lock", { origin = self.origin, aim = self.logic.aim, target = self.target.GUID })
end
function C:Queue(g, phase, delay, mult, preview)
    local h = self.logic:queue(g, phase, now(), delay, mult)
    if not h then
        return nil
    end
    local t = self.target
    h.base_damage = (
        alive(t) and self.inst.components.combat:CalcDamage(t)
        or self.inst.components.combat.defaultdamage * (self.inst.components.combat.playerdamagepercent or 1)
    ) * Balance.ordinary_damage_scale
    if preview and self.warnings[preview] then
        self.warnings[h.id] = self.warnings[preview]
        self.warnings[preview] = nil
    elseif delay > 0 then
        self:Warn(h.id, g)
    end
    self:Trace("released", { phase = phase, id = h.id, base_damage = h.base_damage, multiplier = mult })
    return h
end
function C:ReleaseOpening()
    if not self:KeepTarget() then
        return
    end
    self:Queue(self:OpeningGeometry(), "opening", 0, 0.8, "opening")
end
function C:ChooseFollow()
    if not self:KeepTarget() then
        return
    end
    local target = alive(self.target) and xy(self.target) or nil
    local b = self.logic:choose(target)
    self:Trace("branch", { branch = b, side = self.logic.branch_side, reason = "natural" })
end
function C:AfterOpening()
    if not self:KeepTarget() then
        return
    end
    local b = self.logic.branch or self.logic:choose(alive(self.target) and xy(self.target) or nil)
    if b == "chase" then
        self.logic:phase("chase")
        self:Face(self.logic.aim)
        P.go(self, "chase")
    elseif b == "split" then
        self.logic:phase("split")
        self:Face(self.logic.aim)
        P.go(self, "split")
    else
        self:Recover()
    end
end
function C:BandGeometry(index)
    if self.logic.branch == "chase" then
        return Plan.chase(self.origin, self.logic.aim, index)
    end
    return Plan.split(self.origin, self.logic.aim, self.logic.branch_side, index)
end
function C:WarnFollow()
    if self.logic.branch == "chase" then
        self:Trace("m2-entry", {
            source = self.last_chain,
            origin = self.origin,
            aim = self.logic.aim,
            target = self.target.GUID,
            seq = self.logic.seq,
            pending = #self.logic.pending,
        })
    end
    for i = 1, 3 do
        self:Warn("band" .. i, self:BandGeometry(i))
    end
end
function C:ReleaseBand(index)
    if not self:KeepTarget() then
        return
    end
    local h =
        self:Queue(self:BandGeometry(index), "follow", 0, self.logic.branch == "chase" and 0.9 or 1.1, "band" .. index)
    if h then
        h.band = index
    end
end
function C:Recover()
    self.logic:phase("recovery")
    P.go(self, "recovery")
end
function C:Finish()
    self:ClearPreviews()
    P.stop(self.inst)
    self.logic:finish(now())
    self:Trace("finish")
    self:Release()
    self.internal = true
    self.inst.sg:GoToState("idle")
    self.internal = false
end
function C:StateTakenOver()
    self:Abort("official-state-takeover", false, false)
end
function C:Abort(reason, terminal, return_idle)
    require("ascension.bosses.deerclops.m7").clear(self, reason)
    require("ascension.bosses.deerclops.c3").clear(self)
    require("ascension.bosses.deerclops.m6").clear(self)
    self.logic:interrupt(terminal and reason or "interrupted")
    self.logic.next_at = now() + 8
    self:ClearPreviews()
    P.stop(self.inst)
    self:Release()
    if terminal then
        for k in pairs(self.warnings) do
            self:ClearWarning(k)
        end
    end
    self:Trace("abort", { reason = reason })
    if return_idle and P.owned(self.inst) and alive(self.inst) then
        self.internal = true
        self.inst.sg:GoToState("idle")
        self.internal = false
    end
end
function C:Tick()
    if self.disabled then
        return
    end
    if not alive(self.inst) then
        self:StopController("death")
        return
    end
    local M7 = require("ascension.bosses.deerclops.m7")
    if self.m7 then
        M7.tick(self)
        return
    end
    if M7.eligible(self) then
        M7.start(self)
        return
    end
    if self.logic.state == "opening" or self.logic.state == "chase" or self.logic.state == "split" then
        self:KeepTarget()
    end
    for _, h in ipairs(self.logic:ready(now())) do
        self:ClearWarning(h.id)
        P.strike(h.geometry)
        local origin = self.origin or xy(self.inst)
        local targets = G.TheSim:FindEntities(origin.x, 0, origin.z, 22, { "player" }, { "INLIMBO", "playerghost" })
        for _, t in ipairs(targets) do
            local p = alive(t) and xy(t) or nil
            if p and Logic.contains(h.geometry, p.x, p.z) and t.components.combat:CanBeAttacked(self.inst) then
                local mult = self.logic:damage(h, t.GUID)
                if mult > 0 then
                    local before = t.components.health.currenthealth
                    t.components.combat:GetAttacked(self.inst, h.base_damage * mult)
                    self:Trace(
                        "damage",
                        { id = h.id, target = t.GUID, amount = before - t.components.health.currenthealth }
                    )
                end
            end
        end
        self:Trace("settled", { id = h.id })
    end
    if self.logic.state == "idle" then
        self:Start()
    end
end
function C:OnRemoveFromEntity()
    self:Abort("disable", true, true)
    self.disabled = true
    if self.task then
        self.task:Cancel()
        self.task = nil
    end
end
function C:StopController(reason)
    self:Abort(reason, true, false)
    self.disabled = true
    if self.task then
        self.task:Cancel()
        self.task = nil
    end
end
function M.attach(inst, ordinary_enabled, m7_enabled)
    if inst.components.ascension_deer_prototype then
        return inst.components.ascension_deer_prototype
    end
    if inst.prefab ~= "deerclops" or inst.yule or (ordinary_enabled == false and m7_enabled == false) then
        return nil
    end
    inst:AddComponent("ascension_deer_prototype")
    local controller = inst.components.ascension_deer_prototype
    controller.ordinary_enabled = ordinary_enabled
    controller.m7_enabled = m7_enabled
    return inst.components.ascension_deer_prototype
end
function M.initialize(c, inst)
    c.inst = inst
    c.logic = Logic.new()
    c.history = {}
    c.warnings = {}
    c.task = inst:DoPeriodicTask(0.05, function()
        c:Tick()
    end)
    inst:ListenForEvent("attacked", function(_, data)
        c:Trace(
            "boss-attacked",
            { source = data and data.attacker and data.attacker.prefab or "unknown", amount = data and data.damage }
        )
    end)
    inst:ListenForEvent("healthdelta", function(_, data)
        c:Trace("boss-healthdelta", { source = data and data.cause or "unknown", amount = data and data.amount })
    end)
    inst:ListenForEvent("death", function()
        c:StopController("death")
    end)
    inst:ListenForEvent("entitysleep", function()
        c:Abort("end", true, true)
    end)
    inst:ListenForEvent("onremove", function()
        c:StopController("remove")
    end)
    return c
end
M.methods = C
return M
