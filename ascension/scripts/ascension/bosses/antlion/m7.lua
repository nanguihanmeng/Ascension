-- Independent M7 production controller. core is the first causal slice;
-- unimplemented configurations never silently become a different attack.
local G = rawget(_G, "GLOBAL") or _G
local Base = require("ascension.bosses.antlion.controller").Controller
local M = {}
local C = {}
C.__index = function(_, k)
    return C[k] or Base[k]
end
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
function C:Trace(event, row)
    row = row or {}
    row.event = event
    row.at = G.GetTime()
    row.boss = self.inst.GUID
    row.cast = self.cast
    row.chain = "M7"
    row.phase = self.phase
    row.fight = self.fight
    self.history[#self.history + 1] = row
    if #self.history > 192 then
        table.remove(self.history, 1)
    end
    print("[ASC_AL_M7] " .. G.json.encode(row))
end
function C:CombatStarted()
    self.fight = self.fight + 1
    self.fight_at = G.GetTime()
    self.completed = 0
    self.used = false
    self:Trace("combat-start", { once_per_fight = true })
end
function C:Outstanding()
    for _, e in ipairs(self.objects) do
        if valid(e) and e._asc_al_issued and not (e._asc_al_wave_done or e._asc_al_impact_done) then
            return true
        end
    end
    return false
end
function C:FX(kind, x, z)
    if self:Count() >= 448 then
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
    e._asc_al_mechanism = "M7"
    self.objects[#self.objects + 1] = e
    return e
end
function C:Source(e)
    return Base.Source(self, e) and e._asc_al_mechanism == "M7"
end
function C:Try(target)
    local i = self.inst
    local ordinary = i._asc_al
    if
        self.active
        or self:Count() > 0
        or not self.fight_at
        or self.used
        or self.completed < 1
        or G.GetTime() < math.max(self.ready, self.fight_at + 12)
        or not ordinary
        or ordinary.active
        or ordinary:Count() > 0
        or G.GetTime() < ordinary.ready
        or not alive(i)
        or not alive(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or not i.components.combat
        or not i.components.combat:CanTarget(target)
        or not i.sg
        or i.sg.sg.name ~= "antlion_angry"
        or i.sg:HasStateTag("busy")
        or i:IsAsleep()
    then
        return false
    end
    local x, z = point(i)
    local tx, tz = point(target)
    local d = math.sqrt((tx - x) ^ 2 + (tz - z) ^ 2)
    if d < 4.5 or d > 9 then
        return false
    end
    self.x, self.z, self.ux, self.uz = x, z, (tx - x) / d, (tz - z) / d
    for u = 3.5, 7, 0.5 do
        local gx, gz = self:At(u, 0)
        if not self:Ground(gx, gz, 2.2, false, true) then
            self:Trace("root-rejected", { reason = "illegal-core-corridor" })
            return false
        end
    end
    local screen, reason = require("ascension.bosses.antlion.viewport").get(target, 2)
    if not screen then
        self:Trace("root-rejected", { reason = reason })
        return false
    end
    if #self:Nearby() > 16 then
        self:Trace("root-rejected", { reason = "nearby-capacity" })
        return false
    end
    self.screen = screen
    self.objects = {}
    self.tasks = {}
    self.hits = {}
    self.banks = {}
    self.body_loop = false
    self.arrival = false
    self.cast = self.cast + 1
    self.chain = "M7"
    self.active = true
    self.target = target
    self.used = true
    self.started = G.GetTime()
    self.phase = "push"
    self.phase_at = self.started
    self.brain_owned = i.brain and not i.brain.stopped
    if self.brain_owned then
        i.brain:Stop("asc_al_m7")
    end
    i:ClearBufferedAction()
    i.Physics:Stop()
    i:ForceFacePoint(tx, 0, tz)
    i.sg:GoToState("asc_al_m7")
    i.components.combat:StartAttack()
    self:Body("cast_pre")
    i.SoundEmitter:PlaySound("dontstarve/creatures/together/antlion/cast_pre")
    self:Trace("begin", {
        mode = "full",
        natural = "native-doattack",
        target = target.GUID,
        distance = d,
        origin = { x = x, z = z },
        axis = { x = self.ux, z = self.uz },
        ordinary_completed = self.completed,
    })
    self:FullStart()
    return true
end
function C:Recovery(reason)
    if not self.active or self.phase == "recovery" or self.phase == "quiet" then
        return
    end
    if self:Count() > 0 or self:Outstanding() then
        return
    end
    self.phase = "recovery"
    self.phase_at = G.GetTime()
    self:Body("cast_pst")
    self:Trace("recovery-begin", { seconds = 8, reason = reason, outstanding = false })
end
function C:End(reason)
    if not self.active then
        return
    end
    self.active = false
    self.ready = G.GetTime() + 90
    self:Trace("end", { reason = reason, ready = self.ready, remaining = self:Count() })
    if self.brain_owned and self.inst.brain then
        self.inst.brain:Start("asc_al_m7")
    end
    self.brain_owned = false
    if not self.leaving and self.inst.sg and self.inst.sg:HasStateTag("asc_al_m7_owned") then
        self.inst.sg:GoToState("idle")
    end
    self:Trace("native-return", {
        reason = reason,
        brain_running = self.inst.brain and not self.inst.brain.stopped or false,
        state = self.inst.sg and self.inst.sg.currentstate.name or false,
        remaining = self:Count(),
    })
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
    self:FullUpdate()
end
require("ascension.bosses.antlion.m7_full").install(C)
function M.attach(inst)
    local c = setmetatable({
        inst = inst,
        cast = 0,
        fight = 0,
        ready = 0,
        completed = 0,
        active = false,
        history = {},
        objects = {},
        tasks = {},
        banks = {},
    }, C)
    inst._asc_al_m7 = c
    local ordinary = assert(inst._asc_al)
    local old_end = ordinary.End
    ordinary.End = function(controller, reason)
        local was_active = controller.active
        old_end(controller, reason)
        if was_active and reason == "complete" then
            c.completed = c.completed + 1
        end
    end
    local start, stop = inst.StartCombat, inst.StopCombat
    inst.StartCombat = function(i, ...)
        local before = i.components.combat
        local result = start(i, ...)
        if not before and i.components.combat then
            c:CombatStarted()
        end
        return result
    end
    inst.StopCombat = function(i, ...)
        c:Abort("combat-stopped", true)
        ordinary:Abort("combat-stopped", true)
        return stop(i, ...)
    end
    inst:ListenForEvent("death", function()
        c:Abort("owner-death", true)
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove", true)
    end)
    return c
end
function M.install(api)
    api.AddStategraphPostInit("antlion_angry", function(sg)
        local old = assert(sg.events.doattack).fn
        sg.events.doattack.fn = function(inst, data, ...)
            local c = inst._asc_al_m7
            local rain = inst._asc_al_meteor
            if rain and rain:Busy() then
                return true
            end
            if c and (c.active or c:Try(data and data.target or inst.components.combat.target)) then
                return true
            end
            if c and c:Count() > 0 then
                return true
            end
            return old(inst, data, ...)
        end
    end)
    api.AddStategraphState(
        "antlion_angry",
        api.State({
            name = "asc_al_m7",
            tags = { "busy", "attack", "asc_al_m7_owned" },
            onenter = function(inst)
                inst.Physics:Stop()
            end,
            onupdate = function(inst)
                if inst._asc_al_m7 then
                    inst._asc_al_m7:Update()
                end
            end,
            onexit = function(inst, nextstate)
                local c = inst._asc_al_m7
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
