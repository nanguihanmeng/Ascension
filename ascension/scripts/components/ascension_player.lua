-- Ascension component: ascension_player (generic player options).
--
-- Owns three INDEPENDENT, removable contributions to a player:
--   1. age-based normal-attack growth, sourced through the official
--      combat.externaldamagemultipliers list under OUR key only;
--   2. optional extra health (+10% base HP) via ascension.engine.health, i.e.
--      percentage-preserving and never a SetMaxHealth full-heal;
--   3. optional fixed warm glow, a SEPARATE networked prefab
--      (ascension_player_glow) parented to the player.
--
-- Official contracts honoured (verified against Build 756039):
--   * `Age:GetAge()` is in SECONDS and `Age:GetAgeInDays()` is the day accessor,
--     so growth must feed the DAY accessor (DEV-013).
--   * `combat.lua::CalcDamage` uses the MOUNT's externaldamagemultipliers for an
--     UNARMED attack while riding, but the PLAYER's list when a weapon is used -
--     and never both - so carrying our key on both the player and the current

--   * ghost events are `ms_becameghost` / `ms_respawnedfromghost`; the official
--     age pause on death is NOT touched.
--   * `Rider:GetMount()` is nil after a dismount; a dismount that never fires the
--     `dismounted` event must still clear the previously-ridden mount's key, so
--     the remembered mount is always cleaned.
--
-- This file is server-authoritative only; Apply() is a no-op on a client.
--
-- UNRESOLVED CORE CONTRACT (reported, not hidden): the official health component
-- expresses death penalty as a `penalty` fraction applied in `GetMaxWithPenalty()`.
-- Our contribution writes the RAW `maxhealth` (the same field the official save
-- preserves) and never touches `penalty`, so official penalty/boost/transform
-- rules stay authoritative and are adopted as a new base on change. The exact
-- in-engine interaction between an active penalty and our resize is NOT_RUN.

local scaling = require("ascension.scaling")
local config = require("ascension.config")
local ok_book, scrapbook = pcall(require, "screens/redux/scrapbookdata")
if not ok_book then
    scrapbook = {}
end

local function boss_entry(victim)
    local proxy = victim and victim.components and victim.components.scrapbook_proxy
    local prefab = victim and (victim.scrapbook_proxy or victim.prefab)
    if proxy and type(proxy.GetPrefab) == "function" then
        prefab = proxy:GetPrefab()
    end
    local entry = scrapbook[prefab]
    if entry and (entry.type == "giant" or (entry.type == "creature" and entry.subcat == "smallepic")) then
        return entry.prefab or prefab
    end
end
local Health = require("ascension.engine.health")

-- player_options is our pure policy module (a separate file). It is loaded
-- defensively so a packaging/load-order problem can never break the whole
-- player postinit; when absent the component simply applies nothing.
local ok_po, player_options = pcall(require, "ascension.engine.player_options")
if not ok_po then
    player_options = nil
end

local KEY = "ascension_growth"
local GLOW_PREFAB = "ascension_player_glow"

-- Bounded OnInit reschedule (~10s at 0.5s) so a component attached before the
-- world/config exist still applies instead of silently never applying.
local MAX_INIT_RESCHEDULES = 20

local AscensionPlayer = Class(function(self, inst)
    self.inst = inst
    self.key = KEY
    self.task = nil
    self.retries = 0
    self.inited = false
    self.ghost = false

    -- attack growth bookkeeping
    self.last_mount = nil
    self.attack_mult = nil
    self.last_allowed = nil
    self.defeated_bosses = {}
    self.defeated_count = 0

    -- extra health bookkeeping
    self.extra = Health.new_contribution()
    self.extra_base_max = nil
    self.pending_restore = false

    -- glow
    self.glow = nil

    self._compat = nil
end)

--------------------------------------------------------------------------
-- environment
--------------------------------------------------------------------------

local function engine_env()
    return rawget(_G, "GLOBAL") or _G
end

function AscensionPlayer:World()
    return rawget(_G, "TheWorld")
end

function AscensionPlayer:IsMasterSim()
    local world = self:World()
    return world ~= nil and world.ismastersim == true
end

function AscensionPlayer:WorldComp()
    local world = self:World()
    return world ~= nil and world.components and world.components.ascension_world or nil
end

function AscensionPlayer:Config()
    local wc = self:WorldComp()
    if wc ~= nil and wc.config ~= nil then
        return wc.config
    end
    local rt = rawget(engine_env(), "ascension_runtime")
    return rt and rt.config_effective or nil
end

function AscensionPlayer:Compat()
    if self._compat ~= nil then
        return self._compat
    end
    local wc = self:WorldComp()
    if wc ~= nil and wc.compat ~= nil then
        return wc.compat
    end
    local rt = rawget(engine_env(), "ascension_runtime")
    if rt ~= nil and rt.compat_resolution ~= nil then
        return rt.compat_resolution
    end
    return nil
end

--- The role used for the config's role whitelist: mod characters are excluded by
-- default; every official character resolves to its prefab (eligible).
function AscensionPlayer:GrowthRole()
    local inst = self.inst
    if inst == nil or player_options == nil then
        return nil
    end
    local e = engine_env()
    return player_options.classify_role(
        self:Config(),
        inst.prefab,
        rawget(e, "DST_CHARACTERLIST"),
        rawget(e, "MODCHARACTERLIST"),
        inst.HasTag ~= nil and inst:HasTag("modcharacter")
    )
end

function AscensionPlayer:IsGhost()
    return self.inst ~= nil and self.inst.HasTag ~= nil and self.inst:HasTag("playerghost") == true
end

--- Official character age in DAYS. `Age:GetAge()` returns SECONDS; feeding it
-- straight into the day-capped curve would saturate growth almost immediately,
-- so the official day accessor is used (with a documented seconds fallback).
function AscensionPlayer:AgeDays()
    local age = self.inst ~= nil and self.inst.components and self.inst.components.age or nil
    if age == nil then
        return 0
    end
    if age.GetAgeInDays ~= nil then
        return age:GetAgeInDays() or 0
    end
    if age.GetAge ~= nil then
        local tuning = rawget(engine_env(), "TUNING")
        local day_len = (tuning and tuning.TOTAL_DAY_TIME) or 480
        return math.floor((age:GetAge() or 0) / day_len)
    end
    return 0
end

function AscensionPlayer:Mount()
    local rider = self.inst ~= nil and self.inst.components and self.inst.components.rider or nil
    if rider ~= nil and rider.IsRiding ~= nil and rider:IsRiding() then
        return rider:GetMount()
    end
    return nil
end

local function combat_of(inst)
    return inst ~= nil and inst.components and inst.components.combat or nil
end

-- Engine-correct SourceModifierList signature: (source, m, key). `source` is the
-- entity that owns the modifier so removal deletes ONLY our key of ONLY ours.
local function set_modifier(owner, mult)
    local combat = combat_of(owner)
    local list = combat and combat.externaldamagemultipliers
    if list == nil or list.SetModifier == nil then
        return
    end

    -- Native Set/Remove/Reset call the dirty callback. Recompute on change,
    -- so each normal attack or area target can read a cached number.
    if type(list._modifiers) == "table" and not list._ascension_growth_get then
        local hook = { original = list.Get, dirty = list._dirtycb, active = true }
        hook.update = function()
            local increase, reduction = 0, 1
            for _, source in pairs(list._modifiers) do
                for _, value in pairs(source.modifiers) do
                    if value > 1 then
                        increase = increase + value - 1
                    else
                        reduction = reduction * value
                    end
                end
            end
            hook.value = (1 + increase) * reduction
        end
        hook.refresh = function(inst, native_value)
            if hook.active then
                hook.update()
            end
            if hook.dirty then
                hook.dirty(inst, native_value)
            end
        end
        hook.wrapper = function(modifiers)
            if hook.active then
                return hook.value
            end
            return hook.original(modifiers)
        end
        list._ascension_growth_get = hook
        hook.update()
        list._dirtycb = hook.refresh
        list.Get = hook.wrapper
    end
    list:SetModifier(owner, mult, KEY)
end

local function clear_modifier(owner)
    local combat = combat_of(owner)
    local list = combat and combat.externaldamagemultipliers
    if list == nil or list.RemoveModifier == nil then
        return
    end

    local hook = list._ascension_growth_get
    if hook then
        hook.active = false
        if list.Get == hook.wrapper then
            list.Get = hook.original
        end
        if list._dirtycb == hook.refresh then
            list._dirtycb = hook.dirty
        end
        list._ascension_growth_get = nil
    end
    list:RemoveModifier(owner, KEY)
end

--------------------------------------------------------------------------
-- attack growth
--------------------------------------------------------------------------

function AscensionPlayer:AttackAllowed()
    if player_options == nil then
        return false
    end
    return player_options.attack_enabled(self:Config(), self:Compat(), self:GrowthRole())
end

function AscensionPlayer:ApplyAttack()
    local allowed = self:AttackAllowed()
    local mount = self:Mount()
    local age = allowed and self:AgeDays() or nil
    local mult = allowed and (scaling.player_attack(age) + 0.03 * self.defeated_count) or nil

    -- cheap guard: identical parameters -> no engine writes at all (no
    -- expensive allocation on the 5s poll when nothing changed)
    if allowed == self.last_allowed and mount == self.last_mount and mult == self.attack_mult then
        return
    end

    if allowed then
        set_modifier(self.inst, mult)
        if mount ~= nil then
            set_modifier(mount, mult)
        end
    else
        clear_modifier(self.inst)
        if mount ~= nil then
            clear_modifier(mount)
        end
    end

    -- a mount change (or a dismount that never fired "dismounted") must never
    -- leave our key on the previously-ridden mount
    if self.last_mount ~= nil and self.last_mount ~= mount then
        clear_modifier(self.last_mount)
    end

    self.age_days = age
    self.attack_mult = mult
    self.last_mount = mount
    self.last_allowed = allowed
end

--------------------------------------------------------------------------
-- optional extra health (+10% base HP, percentage-preserving)
--------------------------------------------------------------------------

function AscensionPlayer:ExtraHealthWanted()
    if player_options == nil then
        return false
    end
    return player_options.extra_health_enabled(self:Config(), self:Compat(), self:GrowthRole())
end

function AscensionPlayer:ApplyExtraHealth()
    local health = self.inst ~= nil and self.inst.components and self.inst.components.health or nil
    if health == nil then
        return
    end
    local replica = self.inst.replica and self.inst.replica.health or nil
    if self:ExtraHealthWanted() then
        if self.extra_base_max == nil then
            self.extra_base_max = health.maxhealth
        end
        local mult = player_options.extra_health_multiplier(self:Config())
        -- apply_contribution refuses a dead player, adopts any legitimate
        -- official max change (Wolfgang form / WX-78 upgrade / penalty rules)
        -- and consumes the saved load fraction exactly once.
        Health.apply_contribution(self.extra, health, replica, self.extra_base_max, mult)
        if self.extra.saved_fraction == nil then
            self.pending_restore = false
        end
    else
        if self.extra.active or self.extra.base_max ~= nil then
            Health.detach(self.extra, health, replica) -- restores base, keeps fraction
            self.extra_base_max = nil
        end
        self.pending_restore = false
    end
end

--------------------------------------------------------------------------
-- optional glow (our OWN networked prefab, never the innate Light)
--------------------------------------------------------------------------

function AscensionPlayer:GlowWanted()
    if player_options == nil then
        return false
    end
    if self:IsGhost() then
        return false
    end
    return player_options.glow_enabled(self:Config(), self:Compat(), self:GrowthRole())
end

function AscensionPlayer:RemoveGlow()
    local glow = self.glow
    self.glow = nil
    if glow == nil then
        return
    end
    if glow.IsValid == nil or glow:IsValid() then
        glow:Remove()
    end
end

function AscensionPlayer:ApplyGlow()
    local want = self:GlowWanted()
    -- drop a glow that was removed out from under us (never keep a leak)
    if self.glow ~= nil and self.glow.IsValid ~= nil and not self.glow:IsValid() then
        self.glow = nil
    end
    if want and self.glow == nil then
        local spawn = rawget(_G, "SpawnPrefab")
        if type(spawn) == "function" then
            local glow = spawn(GLOW_PREFAB)
            if glow ~= nil then
                if glow.entity ~= nil and glow.entity.SetParent ~= nil and self.inst.entity ~= nil then
                    glow.entity:SetParent(self.inst.entity)
                end
                self.glow = glow
            end
        end
    elseif not want and self.glow ~= nil then
        self:RemoveGlow()
    end
end

--------------------------------------------------------------------------
-- lifecycle
--------------------------------------------------------------------------

function AscensionPlayer:Apply()
    if self.inert then
        return
    end
    if not self:IsMasterSim() then
        return
    end
    if self:IsGhost() then
        -- ghost suppression: our keys and glow stay cleared until revive
        if self.ghost ~= true then
            self:OnBecameGhost()
        end
        return
    end
    self.ghost = false
    self:ApplyAttack()
    self:ApplyExtraHealth()
    self:ApplyGlow()
end

--- Remove every one of OUR keys / our glow, restoring official values
--- (fraction-preserving, no heal). The innate Light and mount state are untouched.
function AscensionPlayer:Clear()
    clear_modifier(self.inst)
    local mount = self:Mount()
    if mount ~= nil then
        clear_modifier(mount)
    end
    if self.last_mount ~= nil and self.last_mount ~= mount then
        clear_modifier(self.last_mount)
    end
    self.last_mount = nil
    self.attack_mult = nil
    self.last_allowed = nil
    self.age_days = nil

    local health = self.inst ~= nil and self.inst.components and self.inst.components.health or nil
    if health ~= nil then
        local replica = self.inst.replica and self.inst.replica.health or nil
        Health.detach(self.extra, health, replica)
    end
    self.extra_base_max = nil

    self:RemoveGlow()
end

function AscensionPlayer:Listen()
    if self.inst == nil or self.inst.ListenForEvent == nil then
        return
    end
    local fns = {}
    local function add(ev, fn)
        self.inst:ListenForEvent(ev, fn)
        table.insert(fns, { ev, fn })
    end
    add("killed", function(_, data)
        if not self:IsMasterSim() then
            return
        end
        local key = boss_entry(data and data.victim)
        if key and self.defeated_count < 10 and not self.defeated_bosses[key] then
            self.defeated_bosses[key] = true
            self.defeated_count = self.defeated_count + 1
            self:Apply()
        end
    end)
    add("mounted", function()
        self:Apply()
    end)
    add("dismounted", function()
        self:Apply()
    end)
    add("ms_becameghost", function()
        self:OnBecameGhost()
    end)
    add("ms_respawnedfromghost", function()
        self:OnRespawnedFromGhost()
    end)
    self.listeners = fns
end

function AscensionPlayer:Unlisten()
    if self.inst == nil or self.inst.RemoveEventCallback == nil or self.listeners == nil then
        self.listeners = nil
        return
    end
    for _, pair in ipairs(self.listeners) do
        self.inst:RemoveEventCallback(pair[1], pair[2])
    end
    self.listeners = nil
end

function AscensionPlayer:OnBecameGhost()
    self.ghost = true
    self:Clear() -- clear OUR keys and glow; official age pause is untouched
end

function AscensionPlayer:OnRespawnedFromGhost()
    self.ghost = false
    self:Apply()
end

function AscensionPlayer:OnInit()
    if self.inited then
        return
    end
    local cfg = self:Config()
    if cfg == nil then
        -- world/config not ready: reschedule a bounded number of times instead
        -- of never applying.
        if self.retries < MAX_INIT_RESCHEDULES and self.inst ~= nil and self.inst.DoTaskInTime ~= nil then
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
    -- a fully inert config (master off / everything off) allocates nothing at
    -- all: no listeners, no poll task, no keys, no glow.
    if config ~= nil and config.is_inert ~= nil and config.is_inert(cfg) then
        self.inert = true
        return
    end
    self:Listen()
    if self.inst ~= nil and self.inst.DoPeriodicTask ~= nil then
        self.task = self.inst:DoPeriodicTask(5.0, function()
            self:Apply()
        end)
    end
    if self:IsGhost() then
        self.ghost = true
        self:Clear()
    else
        self.ghost = false
        self:Apply()
    end
end

--- Persist our extra-health base + the current fraction. The official health
--- save stores only current HP (players do not save maxhealth), so the fraction
--- is what lets the load path restore exactly once without a silent heal.
function AscensionPlayer:OnSave()
    local health = self.inst ~= nil and self.inst.components and self.inst.components.health or nil
    local extra = health and self.extra.base_max and Health.serialize(self.extra, health)
    if not extra and self.defeated_count == 0 then
        return nil
    end
    return { extra = extra, defeated_bosses = self.defeated_bosses }
end

--- Restore our bookkeeping; the actual resize is DEFERRED so it lands after the
--- official health OnLoad (the next Apply consumes the saved fraction once).
function AscensionPlayer:OnLoad(data)
    if data == nil then
        return
    end
    self.defeated_bosses = {}
    self.defeated_count = 0
    for key, defeated in pairs(type(data.defeated_bosses) == "table" and data.defeated_bosses or {}) do
        if type(key) == "string" and defeated == true and self.defeated_count < 10 then
            self.defeated_bosses[key] = true
            self.defeated_count = self.defeated_count + 1
        end
    end
    if self.inited and not self.inert and self:IsMasterSim() and not self:IsGhost() then
        self:ApplyAttack()
    end
    if data.extra == nil then
        return
    end
    Health.deserialize(self.extra, data.extra)
    if self.extra.saved_fraction ~= nil then
        self.pending_restore = true
    end
end

function AscensionPlayer:OnRemoveFromEntity()
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
    self:Unlisten()
    self:Clear()
    self.extra = Health.new_contribution()
    self.pending_restore = false
end

return AscensionPlayer
