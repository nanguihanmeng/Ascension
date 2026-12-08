-- Ascension component: ascension_enemy (per-entity adapter for ordinary enemies).
--
-- This component is deliberately THIN. The shared `ordinary` manager owns the
-- registry, the bounded update rotation and the contribution maths; the
-- component only bridges the entity lifecycle to that manager:
--
--   OnInit   -> find TheWorld.ordinary_manager and register (with saved data)
--   OnSave   -> manager:serialize   (our base max + current fraction)
--   OnLoad   -> manager:deserialize (deferred, exactly-once restore)
--   Sleep    -> manager:suspend     (leave the update rotation, KEEP our keys)
--   Wake     -> manager:resume      (re-enter; re-assert if we were detached)
--   Remove   -> manager:unregister  (detach only OUR keys, drop listeners)
--
-- INTEGRATION CONTRACT (see ascension.engine.enemy_growth): the world exposes the
-- manager as `TheWorld.ordinary_manager`; `ordinary.install_into_world` sets it.
-- If the world/manager is not ready yet (e.g. an early spawn, or a load before
-- the world component finished), OnInit RESCHEDULES itself a bounded number of
-- times instead of silently never applying.
--
-- No per-entity periodic task is ever created: the manager drives everything.

local AscensionEnemy = Class(function(self, inst)
    self.inst = inst
    self.manager = nil
    self.task = nil
    self.retries = 0
    self.saved = nil
    self.inited = false
end)

-- Bounded reschedule: ~10s at 0.5s, then give up with the unit left unscaled
-- (and logged) rather than leaking a permanent task.
local MAX_RESCHEDULES = 20

function AscensionEnemy:GetManager()
    if self.manager ~= nil then
        return self.manager
    end
    local world = rawget(_G, "TheWorld")
    if world ~= nil then
        local m = world.ordinary_manager
        if m ~= nil and m.register ~= nil then
            self.manager = m
            return m
        end
    end
    return nil
end

function AscensionEnemy:OnInit()
    if self.inited then
        return
    end
    local mgr = self:GetManager()
    if mgr == nil then
        if self.retries < MAX_RESCHEDULES and self.inst ~= nil and self.inst.DoTaskInTime ~= nil then
            self.retries = self.retries + 1
            self.task = self.inst:DoTaskInTime(0.5, function()
                self.task = nil
                self:OnInit()
            end)
        end
        return
    end
    self.inited = true
    self.retries = 0
    mgr:register(self.inst, self.saved)
    self.saved = nil
end

function AscensionEnemy:OnLoad(data)
    if data == nil then
        return
    end
    self.saved = data
    local mgr = self:GetManager()
    if mgr ~= nil and mgr.deserialize ~= nil then
        mgr:deserialize(self.inst, data)
    end
end

function AscensionEnemy:OnSave()
    local mgr = self:GetManager()
    if mgr == nil or mgr.serialize == nil then
        return nil
    end
    return mgr:serialize(self.inst)
end

function AscensionEnemy:OnEntitySleep()
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
    local mgr = self:GetManager()
    if mgr ~= nil and mgr.suspend ~= nil then
        mgr:suspend(self.inst)
    end
end

function AscensionEnemy:OnEntityWake()
    local mgr = self:GetManager()
    if mgr == nil then
        self:OnInit()
        return
    end
    if not self.inited then
        self:OnInit()
    elseif mgr.resume ~= nil then
        mgr:resume(self.inst)
    end
end

function AscensionEnemy:OnRemoveFromEntity()
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
    local mgr = self:GetManager()
    if mgr ~= nil and mgr.unregister ~= nil then
        mgr:unregister(self.inst)
    end
    self.manager = nil
end

return AscensionEnemy
