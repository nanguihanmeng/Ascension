-- One finite screen-space rain per actual combat installation, server damage.
local G = rawget(_G, "GLOBAL") or _G
local V = require("ascension.bosses.antlion.viewport")
local Base = require("ascension.bosses.antlion.controller").Controller
local M = {}
local C = {}
C.__index = C
local function valid(e)
    return e and e:IsValid()
end
local function alive(e)
    return valid(e) and e.components.health and not e.components.health:IsDead() and not e:HasTag("playerghost")
end
C.Count = Base.Count
C.Damage = Base.Damage
function C:Trace(event, row)
    row = row or {}
    row.event = event
    row.at = G.GetTime()
    row.boss = self.inst.GUID
    row.cast = self.cast
    row.chain = "METEOR"
    self.history[#self.history + 1] = row
    if #self.history > 128 then
        table.remove(self.history, 1)
    end
    print("[ASC_AL_METEOR] " .. G.json.encode(row))
end
function C:Busy()
    return self.active or self:Count() > 0
end
function C:Later(t, fn)
    local rec = {}
    self.tasks[#self.tasks + 1] = rec
    rec.task = self.inst:DoTaskInTime(t, function()
        rec.task = nil
        if alive(self.inst) and self.active then
            fn()
        end
    end)
end
function C:Abort(reason)
    for _, r in ipairs(self.tasks) do
        if r.task then
            r.task:Cancel()
            r.task = nil
        end
    end
    for _, e in ipairs(self.objects) do
        if valid(e) then
            e:Remove()
        end
    end
    if self.active then
        self:Trace("end", { reason = reason, remaining = self:Count(), rounds = self.round, impacts = self.impacts })
    end
    self.active = false
    self.phase = "ended"
end
function C:Views()
    local out = {}
    for _, p in ipairs(self.players) do
        if alive(p) then
            local view, reason = V.get(p, 2)
            if not view then
                return nil, reason
            end
            out[#out + 1] = view
        end
    end
    if #out == 0 then
        return nil, "no-live-player"
    end
    return out
end
function C:Drop(cell, n)
    local key = cell.ix .. ":" .. cell.iz
    if (self.cell_counts[key] or 0) >= 3 then
        return
    end
    if self.halted then
        return
    end
    if self:Count() >= 512 then
        self.failed = true
        self.halted = true
        self:Trace("resource-limit", { round = n })
        return
    end
    local map = G.TheWorld.Map
    if not map:IsPassableAtPoint(cell.x, 0, cell.z) or map:IsPointNearHole(G.Vector3(cell.x, 0, cell.z)) then
        return
    end
    local e = G.SpawnPrefab("asc_al_meteor")
    if not e then
        self.failed = true
        self:Trace("spawn-failed")
        return
    end
    e.Transform:SetPosition(cell.x, 0, cell.z)
    e.Transform:SetScale(0.43, 0.43, 0.43)
    self.cell_counts[key] = (self.cell_counts[key] or 0) + 1
    e._asc_al_mechanism = "METEOR"
    e._asc_al_owner = self.inst
    e._asc_al_cast = self.cast
    self.objects[#self.objects + 1] = e
    self:Later(0.9, function()
        if not valid(e) then
            return
        end
        e._asc_al_issued = true
        e.AnimState:SetBank("meteor")
        e.AnimState:SetBuild("meteor")
        e.AnimState:SetMultColour(1, 1, 1, 1)
        e.AnimState:PlayAnimation("crash")
        self:Later(10 * G.FRAMES, function()
            if not valid(e) then
                return
            end
            e._asc_al_impact_done = true
            self.impacts = self.impacts + 1
            self:Damage(cell.x, cell.z, 1.5, 50, "METEOR-round-" .. n)
            -- One sound per batch avoids stacking dozens of identical voices.
            if not self.sounded[n] then
                self.sounded[n] = true
                e.SoundEmitter:PlaySound("dontstarve/common/meteor_impact")
            end
            self:Trace("impact", { round = n, x = cell.x, z = cell.z, physical = 50, radius = 1.5 })
            self:Later(0.25, function()
                if valid(e) then
                    e:Remove()
                end
            end)
        end)
    end)
end
function C:Round(n)
    if not self.active then
        return
    end
    self.round = n
    local views, reason = self:Views()
    if not views then
        self.skipped = self.skipped + 1
        self:Trace("round-rejected", { round = n, reason = reason })
        return
    end
    local cells, err = V.sample_cells(views, 4, 320)
    if not cells then
        self.skipped = self.skipped + 1
        self:Trace("round-rejected", { round = n, reason = err })
        return
    end
    local issued = 0
    for i, cell in ipairs(cells) do
        if (i - 1) % 4 == (n - 1) % 4 then
            self:Drop(cell, n)
            issued = issued + 1
        end
    end
    self:Trace("round", {
        round = n,
        views = views,
        union_cells = #cells,
        issued = issued,
        spacing = 4,
        warning = 0.9,
        radius = 1.5,
        physical = 50,
        active_objects = self:Count(),
    })
end
function C:Start()
    self.cast = self.cast + 1
    self.objects = {}
    self.tasks = {}
    self.hits = {}
    self.players = {}
    self.sounded = {}
    self.cell_counts = {}
    self.halted = false
    self.round = 0
    self.impacts = 0
    self.skipped = 0
    self.failed = false
    if self.mode ~= "on" then
        self:Trace("disabled")
        return
    end
    for _, p in ipairs(G.AllPlayers) do
        if alive(p) and p.userid then
            self.players[#self.players + 1] = p
        end
    end
    self.active = true
    self.phase = "pending"
    self.started = G.GetTime()
    self:Trace("combat-start", { players = #self.players, once = true })
end
function C:Update()
    if not self.active then
        return
    end
    if not alive(self.inst) or not self.inst.components.combat then
        self:Abort("owner-or-combat-ended")
        return
    end
    if G.GetTime() - self.started >= 18 then
        self.failed = true
        self:Abort("bounded-rain-watchdog")
        return
    end
    if self.phase == "pending" then
        local views, reason = self:Views()
        if views then
            self.phase = "rain"
            self.rain_at = G.GetTime()
            self:Trace("begin", { views = views, rounds = 12, interval = 0.35 })
            for n = 1, 12 do
                self:Later((n - 1) * 0.35, function()
                    self:Round(n)
                end)
            end
        elseif G.GetTime() - self.started >= 12 then
            self:Trace("screen-unavailable", { reason = reason })
            self:Abort("screen-unavailable")
        end
    elseif self.phase == "rain" and self.round == 12 and self:Count() == 0 then
        self:Trace("end", {
            reason = "complete",
            remaining = 0,
            rounds = self.round,
            impacts = self.impacts,
            skipped = self.skipped,
            failed = self.failed,
        })
        self.active = false
        self.phase = "ended"
    end
end
function M.attach(inst, mode)
    local c = setmetatable(
        { inst = inst, mode = mode, cast = 0, objects = {}, tasks = {}, hits = {}, history = {}, active = false },
        C
    )
    inst._asc_al_meteor = c
    local start, stop = inst.StartCombat, inst.StopCombat
    inst.StartCombat = function(i, ...)
        local before = i.components.combat
        local r = start(i, ...)
        if not before and i.components.combat then
            c:Start()
        end
        return r
    end
    inst.StopCombat = function(i, ...)
        c:Abort("combat-stopped")
        return stop(i, ...)
    end
    inst:ListenForEvent("death", function()
        c:Abort("owner-death")
    end)
    inst:ListenForEvent("onremove", function()
        c:Abort("owner-remove")
    end)
    inst:DoPeriodicTask(0.1, function()
        c:Update()
    end)
    return c
end
M.Controller = C
return M
