-- Ascension engine module: ORDINARY (non-boss) creature growth + shared manager.
-- Lua 5.1 compatible. No engine global is required: every engine object is

--
-- Scope discipline:
--   * the eligible set is an EXPLICIT, VERIFIED list (never a catch-all and
--     never a catalog boss). Every name was confirmed present in the extracted

--   * the Mod only ADDS a sourced contribution: health via ascension.engine.health
--     (percentage-preserving) and a sourced combat.externaldamagemultipliers
--     entry. It never writes combat.defaultdamage and never edits an official
--     prefab/component source.
--
-- Numbers come from ascension.scaling (single calculation entry) so this module
-- can never drift from the documented .5g HP / .2g damage curve:
--     enemy_health(g, amp) = 1 + 0.50 * g * amp
--     enemy_damage(g, amp) = 1 + 0.20 * g * amp
-- where `amp` is `cfg.growth_amplitude` and collapses to 0 (multiplier 1) unless
-- enabled AND world_growth AND ordinary_growth are all on AND the compat "growth"
-- module was not disabled for this world (ascension.scaling.effects does the
-- first three; the manager adds the compat gate).
--
-- INTEGRATION CONTRACT (chosen once, documented here, NOT wired this pass):
--   The world entity (later integration) creates ONE manager and exposes it as
--   `TheWorld.ordinary_manager`. `ascension_enemy` (the per-entity adapter) looks
--   for exactly that field and calls `register/unregister/suspend/resume/...`.
--   The world calls `manager:update(now, growth)` at least every 0.5s.
--   Two helpers are provided for that integration task:
--       M.new_manager(world, cfg, deps)
--       M.install_into_world(world_entity, cfg, deps)   -- sets .ordinary_manager
--                                                       -- and Register/UnregisterEnemy
--   No world/modmain/registry file is changed by this module.

local scaling = require("ascension.scaling")
local Health = require("ascension.engine.health")

local M = {}

-- Source key for our combat modifier. The engine-correct signature is
--   SourceModifierList:SetModifier(source, m, key)
-- and we pass (ENTITY, mult, M.KEY) so removal deletes ONLY our key of ONLY our
-- source and a third party sharing the same source/entity keeps its keys.
M.KEY = "ascension_ordinary"

-- Genuine (no combat event) quiet time before our contribution may resume after
-- a recruited unit loses its leader and turns hostile again.
M.HOSTILE_QUIET_SECONDS = 30

-- Bound on per-call entity updates: one world tick can never walk the whole
-- registry. 0.5s cadence x 16 => a large wave is caught up within ~1s.
M.MAX_UPDATES_PER_CALL = 16

-- Tags that always mean "do not scale this unit".
M.EXCLUDE_TAGS = {
    "player",
    "playerghost",
    "ghost",
    "corpse",
    "ascension_summon",
    "ascension_event_owned",
    "wall",
    "structure",
    "FX",
    "DECOR",
}

-- Official "not a present combatant" states.
M.UNAVAILABLE_TAGS = {
    "INLIMBO",
    "notarget",
    "noattack",
    "flight",
    "invisible",
    "NOCLICK",
    "playerghost",
}

-- Events that constitute GENUINE combat activity (used only to postpone the
-- hostile-quiet timer). We observe; we never wrap or replace the handlers.
M.COMBAT_EVENTS = { "attacked", "onattackother", "onhitother", "newcombattarget" }

-- Explicit, verified eligible ordinary prefabs. Sorted for deterministic output.
M.PREFABS = {
    "bat",
    "firehound",
    "hound",
    "icehound",
    "spider",
    "spider_warrior",
    "worm",
}

M.ELIGIBLE = {}
for _, name in ipairs(M.PREFABS) do
    M.ELIGIBLE[name] = true
end

--- Whether a prefab name is one of the explicit eligible ordinary prefabs.
-- Never a catch-all: an unknown/nil/boss name is refused.
function M.is_eligible_prefab(prefab)
    return type(prefab) == "string" and M.ELIGIBLE[prefab] == true
end

local function has_any_tag(inst, tags)
    if inst == nil or inst.HasTag == nil then
        return false
    end
    for _, tag in ipairs(tags) do
        if inst:HasTag(tag) then
            return true
        end
    end
    return false
end

--- Whether the unit is a follower/recruited/tamed/friendly or one of OUR units.
-- Follower state is read through the OFFICIAL follower component (GetLeader),
-- and the "leaderchanged" event is the authoritative transition (see manager).
function M.is_friendly(inst)
    if inst == nil then
        return false
    end
    if has_any_tag(inst, M.EXCLUDE_TAGS) then
        return true
    end
    local follower = inst.components and inst.components.follower
    if follower ~= nil and follower.GetLeader ~= nil then
        if follower:GetLeader() ~= nil then
            return true
        end
    end
    return false
end

--- Whether the unit is not a present combatant (limbo / invalid / ghost / ...).
function M.is_unavailable(inst)
    if inst == nil then
        return true
    end
    if inst.IsValid ~= nil and not inst:IsValid() then
        return true
    end
    if inst.IsInLimbo ~= nil and inst:IsInLimbo() then
        return true
    end
    if has_any_tag(inst, M.UNAVAILABLE_TAGS) then
        return true
    end
    return false
end

--- Attach the Mod component to an eligible entity. This is the helper the LATER
-- integration postinit should call for each name in M.PREFABS:
--     AddPrefabPostInit(name, function(inst)
--         if server_sim() then ordinary.attach(inst) end
--     end)
-- `attach` is idempotent and refuses ineligible prefabs.
function M.attach(inst)
    if inst == nil then
        return false, "no-inst"
    end
    if not M.is_eligible_prefab(inst.prefab) then
        return false, "ineligible"
    end
    if inst.AddComponent == nil then
        return false, "no-addcomponent"
    end
    if inst.components ~= nil and inst.components.ascension_enemy ~= nil then
        return true, "present"
    end
    inst:AddComponent("ascension_enemy")
    local comp = inst.components and inst.components.ascension_enemy
    if comp ~= nil and comp.OnInit ~= nil then
        comp:OnInit()
    end
    return true, "attached"
end

--------------------------------------------------------------------------
-- compat gate (read-only)
--------------------------------------------------------------------------

-- Accepts a module-disabled predicate, a {module=true} set, or a compat
-- resolution {disabled={...}}. Anything else is "not disabled" (never a claim
-- of compatibility, only the absence of a known conflict).
local function module_disabled(deps, name)
    if deps == nil then
        return false
    end
    local fn = deps.is_disabled
    if type(fn) == "function" then
        return fn(name) == true
    end
    local set = deps.compat_disabled
    if type(set) == "table" then
        return set[name] == true
    end
    local res = deps.compat
    if type(res) == "table" then
        for _, m in ipairs(res.disabled or {}) do
            if m == name then
                return true
            end
        end
    end
    return false
end

--------------------------------------------------------------------------
-- Shared manager
--------------------------------------------------------------------------

local Manager = {}
Manager.__index = Manager

local function default_now()
    local fn = rawget(_G, "GetTime")
    if type(fn) == "function" then
        return fn()
    end
    if os ~= nil and type(os.clock) == "function" then
        return os.clock()
    end
    return 0
end

--- Build the shared manager. `world` only needs to answer for growth (a
-- GetGrowth()/growth() method or a numeric `growth` field, or deps.get_growth);
-- `cfg` is the effective config; `deps` is optional.
function M.new_manager(world, cfg, deps)
    deps = deps or {}
    local self = setmetatable({
        world = world,
        cfg = cfg,
        deps = deps,
        -- weak-keyed by entity: an entity removed without unregister can never
        -- be kept alive by this registry.
        entries = setmetatable({}, { __mode = "k" }),
        ring = {},
        cursor = 1,
        size = 0, -- NOT `count`: that name is the public method
        last_g = nil,
        hp_mult = 1,
        dmg_mult = 1,
        max_updates = tonumber(deps.max_updates_per_call) or M.MAX_UPDATES_PER_CALL,
        quiet = tonumber(deps.hostile_quiet_seconds) or M.HOSTILE_QUIET_SECONDS,
        now = deps.now or default_now,
        log = deps.log,
        compat_off = module_disabled(deps, "growth"),
    }, Manager)
    if self.max_updates < 1 then
        self.max_updates = 1
    end
    return self
end

--- Create the manager and publish it on a world ENTITY (integration helper).
-- Also installs `RegisterEnemy`/`UnregisterEnemy` convenience aliases so either
-- documented access style resolves to the same object.
function M.install_into_world(world_entity, cfg, deps)
    local world_comp = world_entity
    if world_entity ~= nil and world_entity.components ~= nil and world_entity.components.ascension_world ~= nil then
        world_comp = world_entity.components.ascension_world
    end
    local mgr = M.new_manager(world_comp, cfg, deps)
    if world_entity ~= nil then
        world_entity.ordinary_manager = mgr
        world_entity.RegisterEnemy = function(_, inst)
            return mgr:register(inst)
        end
        world_entity.UnregisterEnemy = function(_, inst)
            return mgr:unregister(inst)
        end
    end
    return mgr
end

function Manager:Now()
    local n = self.now()
    return type(n) == "number" and n or 0
end

--- Effective world growth. Nil/non-number collapses to the last seen value,
--- then to 0, so an unknown world contributes nothing (never fabricated).
function Manager:Growth()
    local g = nil
    if type(self.deps.get_growth) == "function" then
        g = self.deps.get_growth()
    elseif self.world ~= nil then
        if type(self.world.GetGrowth) == "function" then
            g = self.world:GetGrowth()
        elseif type(self.world.growth) == "function" then
            g = self.world:growth()
        elseif type(self.world.growth) == "number" then
            g = self.world.growth
        end
    end
    if type(g) ~= "number" then
        g = self.last_g
    end
    if type(g) ~= "number" then
        g = 0
    end
    return g
end

--- (hp_mult, dmg_mult) for a growth value under this world's config/compat.
function Manager:Multipliers(g)
    if self.compat_off then
        return 1, 1
    end
    local eff = scaling.effects(self.cfg, g, "enemy")
    return (eff and eff.health) or 1, (eff and eff.damage) or 1
end

--------------------------------------------------------------------------
-- registry
--------------------------------------------------------------------------

local function combat_of(inst)
    return inst ~= nil and inst.components and inst.components.combat or nil
end

local function set_damage(inst, mult)
    local combat = combat_of(inst)
    if combat == nil then
        return
    end
    local list = combat.externaldamagemultipliers
    if list ~= nil and list.SetModifier ~= nil then
        -- engine-correct signature: (source_entity, mult, key)
        list:SetModifier(inst, mult, M.KEY)
    end
end

local function clear_damage(inst)
    local combat = combat_of(inst)
    if combat == nil then
        return
    end
    local list = combat.externaldamagemultipliers
    if list ~= nil and list.RemoveModifier ~= nil then
        list:RemoveModifier(inst, M.KEY)
    end
end

function Manager:_listen(entry)
    local inst = entry.inst
    if inst == nil or inst.ListenForEvent == nil then
        return
    end
    local fns = {}
    local function add(ev, fn)
        inst:ListenForEvent(ev, fn)
        table.insert(fns, { ev, fn })
    end
    add("leaderchanged", function(_, data)
        self:_on_leaderchanged(entry, data)
    end)
    for _, ev in ipairs(M.COMBAT_EVENTS) do
        add(ev, function()
            self:_on_combat(entry)
        end)
    end
    entry.listeners = fns
end

function Manager:_unlisten(entry)
    local inst = entry.inst
    if inst == nil or inst.RemoveEventCallback == nil or entry.listeners == nil then
        entry.listeners = nil
        return
    end
    for _, pair in ipairs(entry.listeners) do
        inst:RemoveEventCallback(pair[1], pair[2])
    end
    entry.listeners = nil
end

--- Apply our contribution (health %-preserving + sourced damage multiplier).
function Manager:_apply(entry, hp, dmg)
    local inst = entry.inst
    local health = inst.components and inst.components.health
    if health ~= nil then
        Health.apply_contribution(entry.contrib, health, entry.replica, entry.base_max, hp)
        -- the exactly-once post-load restore is complete once the saved
        -- fraction has been consumed (or the unit is dead and stays dead)
        if entry.contrib.saved_fraction == nil then
            entry.restore_pending = false
        end
    end
    set_damage(inst, dmg)
    entry.hp_mult = hp
    entry.dmg_mult = dmg
    entry.active = true
end

--- Remove ONLY our keys, restoring the official base while preserving the
-- current fraction (never a heal, never a revive, never clobbering a third-party
-- max change).
function Manager:_detach(entry)
    local inst = entry.inst
    local health = inst ~= nil and inst.components and inst.components.health or nil
    if health ~= nil then
        Health.detach(entry.contrib, health, entry.replica)
    end
    clear_damage(inst)
    entry.active = false
end

--- Register an entity. Returns (true, reason) or (false, reason). Idempotent.
-- `saved` is an optional { base_max, fraction } payload from a component OnLoad.
function Manager:register(inst, saved)
    if inst == nil then
        return false, "no-inst"
    end
    local existing = self.entries[inst]
    if existing ~= nil then
        if saved ~= nil then
            self:deserialize(inst, saved)
        end
        return true, "already"
    end
    if not M.is_eligible_prefab(inst.prefab) then
        return false, "ineligible"
    end
    if M.is_unavailable(inst) then
        return false, "unavailable"
    end

    local health = inst.components and inst.components.health
    local entry = {
        inst = inst,
        contrib = Health.new_contribution(),
        base_max = health ~= nil and health.maxhealth or nil,
        replica = inst.replica and inst.replica.health or nil,
        active = false,
        friendly = M.is_friendly(inst),
        suspended = false,
        resume_at = nil,
        hp_mult = nil,
        dmg_mult = nil,
        restore_pending = false,
        listeners = nil,
        removed = false,
    }
    if saved ~= nil then
        Health.deserialize(entry.contrib, saved)
        if entry.contrib.saved_fraction ~= nil then
            entry.restore_pending = true
        end
    end

    self.entries[inst] = entry
    table.insert(self.ring, entry)
    self.size = self.size + 1
    self:_listen(entry)

    -- A unit born mid-day is scaled immediately at the CURRENT growth — but a
    -- deferred (loaded) entity must NOT be scaled until the official health
    -- OnLoad has run, otherwise the saved fraction is consumed against the wrong
    -- base. The first update() performs that restore.
    if not entry.friendly and not entry.restore_pending and not entry.suspended then
        local g = self:Growth()
        local hp, dmg = self:Multipliers(g)
        self:_apply(entry, hp, dmg)
    end
    return true, "ok"
end

--- Full removal: detach our keys, drop listeners, forget the entry. Idempotent.
function Manager:unregister(inst)
    local entry = self.entries[inst]
    if entry == nil then
        return false, "not-registered"
    end
    self:_unlisten(entry)
    self:_detach(entry)
    self.entries[inst] = nil
    entry.removed = true
    local ring = self.ring
    for i = #ring, 1, -1 do
        if ring[i] == entry then
            ring[i] = ring[#ring]
            ring[#ring] = nil
            if self.cursor > #ring then
                self.cursor = 1
            end
            break
        end
    end
    self.size = self.size - 1
    return true, "ok"
end

--- Sleep half of the sleep/wake pair. NON-destructive on purpose: our keys are
--- left in place, so re-registering on wake can never re-apply on top of our own
--- scaled max (which would compound). The entry simply leaves the update
--- rotation.
function Manager:suspend(inst)
    local entry = self.entries[inst]
    if entry == nil then
        return false, "not-registered"
    end
    entry.suspended = true
    return true, "ok"
end

--- Wake half. Re-enters the rotation and re-asserts our contribution if it was
-- detached while the unit was away (friendly/ghost/off).
function Manager:resume(inst)
    local entry = self.entries[inst]
    if entry == nil then
        return false, "not-registered"
    end
    entry.suspended = false
    if not entry.friendly and not M.is_unavailable(inst) then
        local g = self:Growth()
        local hp, dmg = self:Multipliers(g)
        self:_apply(entry, hp, dmg)
    end
    return true, "ok"
end

--- Serialize our per-entity facts (base + current fraction) for the component.
function Manager:serialize(inst)
    local entry = self.entries[inst]
    if entry == nil then
        return nil
    end
    local health = inst ~= nil and inst.components and inst.components.health or nil
    return Health.serialize(entry.contrib, health)
end

--- Restore a saved payload (deferred: consumed exactly once by the next apply).
function Manager:deserialize(inst, data)
    local entry = self.entries[inst]
    if entry == nil or data == nil then
        return false
    end
    Health.deserialize(entry.contrib, data)
    if entry.contrib.saved_fraction ~= nil then
        entry.restore_pending = true
    end
    return true
end

function Manager:_on_leaderchanged(entry, data)
    local new = data ~= nil and data.new or nil
    if new ~= nil then
        -- recruited/tamed: remove OUR contribution immediately, %-preserving,
        -- without touching the official follower behaviour or loot.
        entry.friendly = true
        entry.resume_at = nil
        self:_detach(entry)
    else
        -- leader lost: the unit turns hostile again, but our contribution only
        -- resumes after a genuine quiet window (see _on_combat/update).
        entry.friendly = false
        entry.resume_at = self:Now() + self.quiet
    end
end

function Manager:_on_combat(entry)
    -- any genuine combat event restarts the quiet timer
    if entry.resume_at ~= nil then
        entry.resume_at = self:Now() + self.quiet
    end
end

function Manager:_update_entry(entry, now, hp, dmg)
    if entry.suspended then
        return
    end
    local inst = entry.inst
    if M.is_unavailable(inst) then
        if entry.active then
            self:_detach(entry)
        end
        return
    end
    local health = inst.components and inst.components.health
    if health ~= nil and Health.is_dead(health) then
        -- never scale/refresh a corpse (and never revive it)
        if entry.active then
            self:_detach(entry)
        end
        return
    end
    local friendly = entry.friendly or M.is_friendly(inst)
    entry.friendly = friendly
    if friendly then
        if entry.active then
            self:_detach(entry)
        end
        return
    end
    if entry.resume_at ~= nil then
        if now >= entry.resume_at then
            entry.resume_at = nil
        else
            return
        end
    end
    if not entry.active then
        self:_apply(entry, hp, dmg)
        return
    end
    if entry.restore_pending or entry.hp_mult ~= hp or entry.dmg_mult ~= dmg then
        self:_apply(entry, hp, dmg)
    end
end

--- Bounded round-robin update. At most `max_updates` entries are touched per
-- call; a large wave is fully caught up over a few ticks. Never scans the world.
function Manager:update(now, g)
    if type(now) ~= "number" then
        now = self:Now()
    end
    if type(g) ~= "number" then
        g = self:Growth()
    end
    self.last_g = g
    local hp, dmg = self:Multipliers(g)
    self.hp_mult, self.dmg_mult = hp, dmg

    local ring = self.ring
    local n = #ring
    if n == 0 then
        return 0
    end
    local limit = math.min(self.max_updates, n)
    local processed, scanned = 0, 0
    local i = self.cursor
    -- Prune in the same bounded rotation as updates. A separate full-ring
    -- validity pass would still touch every enemy despite the update limit.
    while scanned < limit and #ring > 0 do
        if i > #ring then
            i = 1
        end
        local entry = ring[i]
        local dead = entry == nil or entry.removed or entry.inst == nil
        if not dead and entry.inst.IsValid ~= nil then
            dead = not entry.inst:IsValid()
        end
        scanned = scanned + 1
        if dead then
            if entry ~= nil and not entry.removed then
                self:_unlisten(entry)
                if entry.inst ~= nil then
                    self.entries[entry.inst] = nil
                end
                self.size = math.max(0, self.size - 1)
                entry.removed = true
            end
            ring[i] = ring[#ring]
            ring[#ring] = nil
        else
            processed = processed + 1
            self:_update_entry(entry, now, hp, dmg)
            i = i + 1
        end
    end
    self.cursor = i <= #ring and i or 1
    return processed
end

--- Remove our keys from every registered entity and forget everything. Only OUR
-- keys are touched, so a third-party modifier survives teardown.
function Manager:teardown()
    for _, entry in pairs(self.entries) do
        self:_unlisten(entry)
        self:_detach(entry)
        entry.removed = true
    end
    self.entries = setmetatable({}, { __mode = "k" })
    self.ring = {}
    self.cursor = 1
    self.size = 0
end

function Manager:count()
    return self.size
end

M.Manager = Manager

return M
