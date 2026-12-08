-- Runtime Boss participation, scaling, rewards and save state.
local Encounter = require("ascension.engine.encounter")
local Health = require("ascension.engine.health")
local Registry = require("ascension.engine.registry")
local scaling = require("ascension.scaling")
local DeathLoot = require("ascension.engine.native_death_loot")

-- Optional modules: a not-yet-assembled module must leave the boss running.
local ok_loc, Localization = pcall(require, "ascension.localization")
if not ok_loc then
    Localization = nil
end
local ok_compat, Compat = pcall(require, "ascension.compat")
if not ok_compat then
    Compat = nil
end

-- Our ONE external damage-modifier key. Only this key is ever removed.
local DAMAGE_MOD_KEY = "ascension_boss_growth"
-- Tags that disqualify a death reward: bodies created by us, by an optional
-- event, by a scenario, or by an explicit debug/helper path are never a
-- "naturally engaged catalog boss". There is no universal engine API that
-- distinguishes a console-spawned body from a natural one, so this is a
-- BEST-EFFORT tag boundary and is documented as such.
local REWARD_EXCLUDE_TAGS = {
    "ascension_summon",
    "ascension_event_owned",
    "ascension_scenario_owned",
    "ascension_debug",
    "ascension_helper",
    "debug",
    "helper",
}
local GEMS = { "orangegem", "greengem", "yellowgem" }

-- Loaded in the ENGINE global environment: `GLOBAL` is a mod-sandbox construct
-- and must not be assumed here. Use _G/rawget for our namespaced runtime.
local function env()
    return rawget(_G, "GLOBAL") or _G
end

local function ascension_runtime()
    local e = env()
    return e and rawget(e, "ascension_runtime") or nil
end

local AscensionBoss = Class(function(self, inst)
    self.inst = inst
    self.boss_id = nil
    self.encounter = nil
    self.contrib = Health.new_contribution()
    self.base_max = nil
    -- The official component our base/applied bookkeeping describes. Off-state
    -- bodies (e.g. wagboss_robot) have NO health at Setup; it is ADDED later by
    -- the official SetCombatEnabled(true), and every such creation is a NEW
    -- component. Keeping its identity lets us tell a real replacement from a
    -- normal refresh without re-running Setup or adding listeners.
    self._health_comp = nil
    self.update_task = nil
    self.health_task = nil
    self.announced = false
    self.reward_given = false
    self.wake_ready = false
    self.health_restore_pending = false
    self._damage_mod_applied = false
    self._death_handled = false
end)

function AscensionBoss:WorldComp()
    return TheWorld ~= nil and TheWorld.components ~= nil and TheWorld.components.ascension_world or nil
end

function AscensionBoss:Config()
    local w = self:WorldComp()
    if w ~= nil and w.config ~= nil then
        return w.config
    end
    -- Fallback so an early-spawning boss still sees the normalised config.
    local runtime = ascension_runtime()
    return runtime and runtime.config_effective or nil
end

--- Is a known-compat module disabled by the RESOLVED plan for this session?
-- Reads the canonical `runtime.compat_resolution` first; when only the raw
-- enabled-mod set exists it is resolved defensively (never a cfg-only guess).
-- An UNKNOWN mod is not a claim of compatibility and disables nothing.
function AscensionBoss:ModuleDisabled(module_id)
    if Compat == nil or module_id == nil then
        return false
    end
    local res = nil
    local runtime = ascension_runtime()
    if runtime ~= nil then
        res = runtime.compat_resolution
        if res == nil and runtime.compat ~= nil and type(runtime.compat.resolve) == "function" then
            local ok, resolved = pcall(runtime.compat.resolve, runtime.enabled_mods or {})
            if ok then
                res = resolved
            end
        end
    end
    if res == nil then
        return false
    end
    local ok, disabled = pcall(Compat.is_disabled, res, module_id)
    return ok and disabled == true
end

local function shadow_copy(t)
    local out = {}
    for k, v in pairs(t or {}) do
        out[k] = v
    end
    return out
end

-- Apply the resolved compatibility policy to encounter tracking.
function AscensionBoss:EncounterConfig()
    local cfg = self:Config()
    local stats_off = self:ModuleDisabled("boss_stats")
    local mp_off = self:ModuleDisabled("boss_mp_scaling")
    local rewards_off = self:ModuleDisabled("rewards")
    if stats_off or mp_off or rewards_off then
        cfg = shadow_copy(cfg)
        -- Tracking must not cite a contribution that the resolved policy has
        -- actually disabled; otherwise a fully-disabled boss would still run a
        -- lifecycle (and a "stats-only" one at that).
        if stats_off then
            cfg.boss_growth = false
        end
        if mp_off then
            cfg.multiplayer_scaling = false
        end
        if rewards_off then
            cfg.bonus_rewards = false
        end
    end
    return cfg
end

--- Config used for boss STATS. `boss_stats` removes our world-growth health /
-- damage contribution only; the independent participant coefficient is removed
-- by `boss_mp_scaling` separately (Wrath disables both).
function AscensionBoss:StatsConfig()
    local cfg = self:Config()
    if self:ModuleDisabled("boss_stats") then
        cfg = shadow_copy(cfg or {})
        cfg.boss_growth = false
    end
    return cfg
end

--- The canonical growth/n this fight must use: the CONFIRMED lock while one
-- exists (active or awaiting post-load resume), else the live world value.
function AscensionBoss:LockGrowth()
    local lock = self.encounter ~= nil and self.encounter.lock or nil
    if lock ~= nil and type(lock.growth) == "number" then
        return lock.growth
    end
    local w = self:WorldComp()
    if w ~= nil and type(w.GetGrowth) == "function" then
        local g = w:GetGrowth()
        if type(g) == "number" then
            return g
        end
    end
    return 0
end

function AscensionBoss:LockParticipants()
    local enc = self.encounter
    local n = nil
    if enc ~= nil and enc.lock ~= nil then
        n = enc.lock.n
    end
    if n == nil and enc ~= nil then
        n = enc.n_participants
    end
    n = tonumber(n) or 1
    if n < 1 then
        n = 1
    end
    return math.floor(n)
end

--- One pure scaling result for this boss under the actual module policy.
function AscensionBoss:Effects()
    local e = scaling.effects(self:StatsConfig(), self:LockGrowth(), "boss", self:LockParticipants(), self.boss_id)
    if self:ModuleDisabled("boss_mp_scaling") then
        e.multiplayer_health = 1
        e.health_total = e.health
    end
    return e
end

function AscensionBoss:Setup(prefab)
    local b = Registry.entry_for_prefab(prefab)
    if b == nil then
        -- Not a boss we own; leave the component inert rather than guessing.
        self.disabled_reason = "not-a-catalog-boss"
        return false
    end
    -- A pure movement/visual adapter (sharkboi_water) has NO health or combat of
    -- its own: never attach a kit or a shared-health link to it.
    if Registry.is_noncombat_body(prefab) then
        self.disabled_reason = "noncombat-movement-adapter"
        return false
    end
    self.boss_id = b.id

    local activation = Registry.activation(prefab)
    if activation == "nonattacking" then
        -- Official non-attacking body (e.g. stalker_forest). The kit exists for
        -- parity but must not run: record the reason truthfully.
        self.disabled_reason = "official-nonattacking-body"
        return false
    end

    self.encounter = self:MakeEncounter()

    self:CaptureHealth()
    self:SyncDamageMultiplier()

    self.inst:ListenForEvent("death", function(inst, data)
        self:OnDeath(data)
    end)
    DeathLoot.Attach(self)
    self:ListenCombat()

    -- An entity loaded / component attached mid-fight already has an official
    -- combat target: start the correct encounter immediately instead of waiting
    -- for a fresh event.
    self:NotePlayer(self:CurrentTarget(), GetTime())

    if self.inst.DoPeriodicTask ~= nil then
        self.update_task = self.inst:DoPeriodicTask(0.5, function()
            self:Update()
        end)
        self.health_task = self.inst:DoPeriodicTask(2.0, function()
            self:RefreshHealth()
        end)
    end
    self.wake_ready = true
    return true
end

function AscensionBoss:MakeEncounter()
    return Encounter.new({
        cfg = self:EncounterConfig(),
        boss_id = self.boss_id,
        deps = { now = GetTime },
    })
end

function AscensionBoss:HeadUsable(head)
    if head == nil or head.Transform == nil then
        return false
    end
    if head.IsValid ~= nil and not head:IsValid() then
        return false
    end
    local health = head.components and head.components.health or nil
    if health ~= nil then
        if health.IsDead ~= nil and health:IsDead() then
            return false
        end
        if health.IsInvincible ~= nil and health:IsInvincible() then
            return false
        end
    end
    local sg = head.sg
    if sg ~= nil and sg.HasStateTag ~= nil then
        if sg:HasStateTag("dead") then
            return false
        end
        if sg:HasStateTag("underground") or sg:HasStateTag("burrowed") then
            return false
        end
    end
    -- An entity hidden by the engine (or by its own presentation code) is not a
    -- legal cast anchor even though its Transform remains readable.
    local ent = head.entity
    if ent ~= nil and type(ent.IsVisible) == "function" then
        if ent:IsVisible() == false then
            return false
        end
    elseif type(head.IsVisible) == "function" then
        if head:IsVisible() == false then
            return false
        end
    end
    return true
end

-- Use the visible worm head for participation range when available.
function AscensionBoss:ParticipationAnchor()
    if self.inst == nil then
        return nil
    end
    if self.boss_id == "worm_boss" then
        local chunks = self.inst.chunks
        if type(chunks) == "table" then
            for i = #chunks, 1, -1 do
                local c = chunks[i]
                local head = c and c.head
                if self:HeadUsable(head) then
                    return head
                end
            end
        end
        return nil
    end
    return self.inst
end

--- Adopt the official health component our bookkeeping describes.
-- `prefabs/wagboss_robot.lua` ConfigureOff -> SetCombatEnabled(false) REMOVES
-- health/combat, and ConfigureHostile -> SetCombatEnabled(true) ADDS a FRESH
-- health component. When the identity differs, our base/applied pair describes
-- a component that no longer exists: drop ONLY our bookkeeping so the current
-- official max is captured and contributed exactly once. A genuinely pending
-- post-load `saved_fraction` was never consumed, so it is preserved verbatim.
-- No health component is ever created here: an off body stays off.
function AscensionBoss:CaptureHealth()
    local health = self.inst.components and self.inst.components.health
    if health == nil then
        return false
    end
    if self._health_comp ~= health then
        if self._health_comp ~= nil or self.base_max ~= nil then
            local pending = self.contrib.saved_fraction
            self.contrib.base_max = nil
            self.contrib.applied_max = nil
            self.contrib.active = false
            self.contrib.saved_fraction = pending
            self.health_restore_pending = pending ~= nil
            self.base_max = nil
        end
        self._health_comp = health
        self.bwb_health_factor = nil
    end
    -- Capture the CURRENT official max at the normal entry point (never a
    -- guessed TUNING value), including a late off -> hostile creation.
    if self.base_max == nil then
        self.base_max = health.maxhealth
    end
    self.replica_health = self.inst.replica and self.inst.replica.health or nil
    return true
end

-- BWB applies a ratio to the live max when its own participant count changes.
function AscensionBoss:BWBHealthFactor()
    local bwb = self.inst.components and self.inst.components.bwb_bossdamage
    local tuning = TUNING
    local modifiers = tuning and tuning.BWB_BOSSHEALTH_MODIFIERS
    local modifier = bwb and bwb.inst == self.inst and modifiers and modifiers[self.inst.prefab]
    if type(modifier) ~= "number" or modifier <= 0 then
        return nil
    end
    if type(bwb.UpdateHealthScale) ~= "function" then
        return nil
    end
    local factor = 1 + modifier * math.max(0, (tonumber(bwb.bosshealth_count) or 1) - 1)
    return tuning.BWB_DYNAMICBOSS == true and factor or nil, factor
end

function AscensionBoss:HealthMultiplier(bwb_factor)
    local e = self:Effects()
    local m = (not bwb_factor and e.health_total) or e.health or 1
    if type(m) ~= "number" or m ~= m or m <= 0 then
        return 1
    end
    return m
end

--- Normal official attack damage is scaled by installing OUR key on the
-- boss combat's `externaldamagemultipliers`. That list is consulted by the
-- OFFICIAL Combat:CalcDamage for every ordinary attack, so the brain's own
-- attacks are scaled exactly once.
function AscensionBoss:SyncDamageMultiplier()
    local combat = self.inst ~= nil and self.inst.components and self.inst.components.combat or nil
    local list = combat ~= nil and combat.externaldamagemultipliers or nil
    if list == nil or type(list.SetModifier) ~= "function" then
        return false
    end
    local mult = self:Effects().damage or 1
    if type(mult) ~= "number" or mult ~= mult or mult <= 0 then
        mult = 1
    end
    if mult == 1 then
        -- NEVER Reset()/RemoveModifier without our key: other sources' modifiers
        -- must survive our contribution being disabled.
        if self._damage_mod_applied and type(list.RemoveModifier) == "function" then
            local ok = pcall(list.RemoveModifier, list, self.inst, DAMAGE_MOD_KEY)
            self._damage_mod_applied = false
            return ok == true
        end
        return false
    end
    local ok = pcall(list.SetModifier, list, self.inst, mult, DAMAGE_MOD_KEY)
    if ok then
        self._damage_mod_applied = true
    end
    return ok == true
end

function AscensionBoss:RemoveDamageMultiplier()
    if not self._damage_mod_applied then
        return
    end
    local combat = self.inst ~= nil and self.inst.components and self.inst.components.combat or nil
    local list = combat ~= nil and combat.externaldamagemultipliers or nil
    self._damage_mod_applied = false
    if list ~= nil and type(list.RemoveModifier) == "function" then
        pcall(list.RemoveModifier, list, self.inst, DAMAGE_MOD_KEY)
    end
end

function AscensionBoss:RefreshHealth()
    -- Capture at the NORMAL entry. A body that was off at Setup has no health
    -- then; the official activation adds one later, and this is the only place
    -- we adopt it (no re-Setup, no duplicated task/listener). The capture also
    -- detects a REAL component replacement after combat was left and re-entered.
    self:CaptureHealth()
    local health = self.inst.components and self.inst.components.health
    if health == nil or self.base_max == nil then
        return
    end
    local factor, observed = self:BWBHealthFactor()
    local previous = self.bwb_health_factor
    local mult = self:HealthMultiplier(factor)
    if factor or previous or self.bwb_health_loaded then
        local contrib, reported = self.contrib, health.maxhealth
        local base = contrib.base_max or self.base_max
        local loaded = self.bwb_health_loaded
        if loaded or not contrib.applied_max then
            -- Native max is reconstructed before the saved BWB count is reapplied.
            local ratio = (factor or 1) / (loaded or 1)
            if math.abs(reported - self.base_max * ratio) <= Health.EPS then
                base = self.base_max
            elseif math.abs(reported - self.base_max) <= Health.EPS then
                base = self.base_max
            else
                base = reported
            end
        else
            local ratio = (factor or (previous and observed) or 1) / (previous or 1)
            if
                math.abs(reported - contrib.applied_max) > Health.EPS
                and math.abs(reported - contrib.applied_max * ratio) > Health.EPS
            then
                -- An actual native stage/setter can establish a new base.
                base = reported
            end
        end
        self.bwb_health_factor = factor
        self.bwb_health_loaded = nil
        Health.apply_contribution(contrib, health, self.replica_health, base, mult * (factor or 1), true)
    else
        Health.apply_contribution(self.contrib, health, self.replica_health, self.base_max, mult)
    end
    -- the exactly-once post-load restore is complete once the saved fraction is
    -- consumed (or the entity is dead and will never be revived)
    if self.contrib.saved_fraction == nil then
        self.health_restore_pending = false
    end
end

--- A genuine, present player (never a ghost / limbo / invalid entity).
function AscensionBoss:IsGenuinePlayer(ent)
    if ent == nil or ent.HasTag == nil then
        return false
    end
    if not ent:HasTag("player") then
        return false
    end
    if ent:HasTag("playerghost") then
        return false
    end
    if ent.IsInLimbo ~= nil and ent:IsInLimbo() then
        return false
    end
    if ent.IsValid ~= nil and not ent:IsValid() then
        return false
    end
    return true
end

--- The official combat target if it is a genuine player, else nil.
function AscensionBoss:CurrentTarget()
    local combat = self.inst.components and self.inst.components.combat
    local target = combat and combat.target
    if self:IsGenuinePlayer(target) then
        return target
    end
    return nil
end

function AscensionBoss:NotePlayer(ent, now)
    if self.encounter == nil or self.disabled_reason ~= nil then
        return
    end
    if not self:IsGenuinePlayer(ent) then
        return
    end
    local world = self:WorldComp()
    local w = world and world.world or nil
    local state = self.encounter.state
    if state == "idle" or state == "ended" then
        self.encounter:begin({ ent }, w)
    else
        self.encounter:note_participant(ent, now)
    end
end

function AscensionBoss:ListenCombat()
    -- Track participants/aggression without wrapping official handlers. All
    -- three official events are observed so a fight that never fires a fresh
    -- "newcombattarget" (same target, sustained combat) stays active.
    self.inst:ListenForEvent("newcombattarget", function(inst, data)
        self:NotePlayer(data ~= nil and data.target or nil)
    end)
    -- the boss is attacked -> data.attacker is the aggressor
    self.inst:ListenForEvent("attacked", function(inst, data)
        self:NotePlayer(data ~= nil and data.attacker or nil)
    end)
    -- the boss attacks -> data.target is who it hit
    self.inst:ListenForEvent("onattackother", function(inst, data)
        self:NotePlayer(data ~= nil and data.target or nil)
    end)
    self.inst:ListenForEvent("onhitother", function(inst, data)
        self:NotePlayer(data ~= nil and data.target or nil)
    end)
end

function AscensionBoss:Update()
    if not self.wake_ready or self.encounter == nil then
        return
    end
    if self.disabled_reason ~= nil then
        return
    end
    local now = GetTime()

    -- Keep the official damage multiplier aligned with the CONFIRMED lock. A
    -- world phase boundary cannot change an existing fight; a quiet exit drops
    -- the lock and the next confirmation adopts the new world growth.
    self:SyncDamageMultiplier()

    -- Refresh / (re)start from the LIVE official combat target. This is a cheap
    -- component read, never a world scan, and keeps sustained combat active
    -- without relying on a fresh event each time.
    local health = self.inst.components and self.inst.components.health
    local dead = health ~= nil and health.IsDead ~= nil and health:IsDead()
    if not dead then
        local target = self:CurrentTarget()
        if target ~= nil then
            self:NotePlayer(target, now)
            local state = self.encounter.state
            if state == "active" or state == "confirming" then
                self.encounter:note_activity(now)
            end
        end
    else
        self.health_restore_pending = false
    end

    if self.health_restore_pending then
        self:RefreshHealth()
    end

    local anchor = self:ParticipationAnchor() or self.inst
    local x, _, z = anchor.Transform:GetWorldPosition()
    self.encounter:update(now, { x = x, z = z })
end

--- The player-facing afflicter name, with a legit PET's leader credited first.
-- Returns nil for an environment/unknown death (the localized environment
-- fallback is then used); never a raw prefab id.
function AscensionBoss:AfflicterName(afflicter)
    if afflicter == nil then
        return nil
    end
    local function display(ent)
        if ent == nil or type(ent.GetDisplayName) ~= "function" then
            return nil
        end
        local ok, name = pcall(ent.GetDisplayName, ent)
        if ok and type(name) == "string" and name ~= "" then
            return name
        end
        return nil
    end
    -- A follower/pet attributes the kill to its genuine player leader.
    local follower = afflicter.components and afflicter.components.follower or nil
    local leader = follower ~= nil and follower.leader or nil
    if leader ~= nil and self:IsGenuinePlayer(leader) then
        local name = display(leader)
        if name ~= nil then
            return name
        end
    end
    return display(afflicter)
end

--- Whether the kill announcement module is actually allowed.
function AscensionBoss:AnnounceEnabled()
    local cfg = self:Config()
    if cfg ~= nil and cfg.enabled == false then
        return false
    end
    return not self:ModuleDisabled("boss_announcements")
end

--- A completed catalog boss kill by a REAL, present player is reward-eligible.
-- This is a tag/state BOUNDARY, not proof of natural spawn: DST has no universal
-- "console vs natural origin" API. Explicit debug/helper/owned bodies are
-- excluded; an ordinary catalog boss with genuine participation is accepted.
function AscensionBoss:RewardEligible()
    if self.boss_id == nil then
        return false
    end
    local prefab = self.inst ~= nil and self.inst.prefab or nil
    if prefab ~= nil and Registry.is_noncombat_body(prefab) then
        return false
    end
    if self.inst ~= nil and type(self.inst.HasTag) == "function" then
        for i = 1, #REWARD_EXCLUDE_TAGS do
            if self.inst:HasTag(REWARD_EXCLUDE_TAGS[i]) then
                return false
            end
        end
    end
    local enc = self.encounter
    if enc == nil then
        return false
    end
    for ent in pairs(enc.targets or {}) do
        if self:IsGenuinePlayer(ent) then
            return true
        end
    end
    for ent in pairs(enc.participants or {}) do
        if self:IsGenuinePlayer(ent) then
            return true
        end
    end
    return false
end

local function reward_roll(rng)
    local roll = rng()
    return type(roll) == "number" and roll == roll and roll or 1
end

function AscensionBoss:RewardEnabled(cfg)
    return cfg ~= nil and cfg.enabled ~= false and cfg.bonus_rewards == true and not self:ModuleDisabled("rewards")
end

function AscensionBoss:SpawnReward(prefab)
    local gem = SpawnPrefab(prefab)
    if gem == nil then
        return false
    end
    if self.inst.Transform ~= nil and gem.Transform ~= nil then
        local x, _, z = self.inst.Transform:GetWorldPosition()
        gem.Transform:SetPosition(x, 0, z)
    end
    return true
end

function AscensionBoss:GrantReward()
    local rng = (self.encounter and self.encounter.rng) or math.random
    local cfg = self:Config()
    local preset = cfg and cfg.preset
    local chance = preset == "light" and 0.10 or preset == "challenge" and 1 or 0.25
    local granted = false
    if reward_roll(rng) < chance then
        local pick = math.max(1, math.min(#GEMS, math.floor(reward_roll(rng) * #GEMS) + 1))
        granted = self:SpawnReward(GEMS[pick])
    end
    if preset == "challenge" and reward_roll(rng) < 0.05 then
        granted = self:SpawnReward("opalpreciousgem") or granted
    end
    return granted
end

function AscensionBoss:CanCopyDeathLoot()
    local health = self.inst.components.health
    if self.death_loot_closed or self.copying_death_loot or not health or not health:IsDead() then
        return false
    end
    local cfg = self:Config()
    return self:RewardEnabled(cfg) and cfg.preset == "challenge" and self:RewardEligible()
end

function AscensionBoss:DuplicateDeathLoot(name, loot)
    if not self:CanCopyDeathLoot() then
        return
    end
    if not DeathLoot.Identity(name, loot) then
        self:DeathLootSkip(name, "unverified-item")
        return
    end
    self.death_loot_seen = self.death_loot_seen or {}
    local identity = loot.GUID or loot
    if self.death_loot_seen[identity] then
        return
    end
    self.death_loot_seen[identity] = true
    if self.double_death_loot == nil then
        local rng = (self.encounter and self.encounter.rng) or math.random
        self.double_death_loot = reward_roll(rng) < 0.20
    end
    if not self.double_death_loot then
        return
    end
    self.copying_death_loot = true
    local ok, copy, reason = pcall(DeathLoot.Copy, self.inst.components.lootdropper, name, loot)
    self.copying_death_loot = false
    if not ok or not copy then
        self:DeathLootSkip(name, ok and reason or "copy-error")
    end
end

function AscensionBoss:DeathLootSkip(name, reason)
    print("[Ascension] death loot copy skipped", self.inst.prefab, name, reason)
end

function AscensionBoss:OnDeath(data)
    if self.encounter ~= nil then
        self.encounter:on_death(GetTime())
    end
    -- Duplicate death listeners / a reloaded entity never announce or reward
    -- twice; the settled flags are persisted in OnSave.
    if self._death_handled then
        return
    end
    self._death_handled = true
    local cfg = self:Config()

    if not self.announced then
        self.announced = true
        if self:AnnounceEnabled() then
            local lang = (cfg ~= nil and cfg.language) or "zh"
            local prefab = (self.inst ~= nil and self.inst.prefab) or self.boss_id
            local afflicter = data ~= nil and (data.afflicter or data.attacker) or nil
            local msg = nil
            if Localization ~= nil then
                msg = Localization.boss_death(lang, prefab or "boss", self:AfflicterName(afflicter))
            end
            if msg == nil then
                msg = string.format("Ascension: %s has fallen", tostring(prefab or "boss"))
            end
            if TheNet ~= nil and type(TheNet.Announce) == "function" then
                pcall(TheNet.Announce, TheNet, msg)
            end
        end
    end

    -- Settle the reward EXACTLY once for this death BEFORE the RNG/spawn.
    if not self.reward_given then
        self.reward_given = true
        if self:RewardEnabled(cfg) and self:RewardEligible() then
            self:GrantReward()
        end
    end
end

function AscensionBoss:OnSave()
    if self.encounter == nil then
        return nil
    end
    local health = self.inst.components and self.inst.components.health
    return {
        encounter = self.encounter:serialize(),
        -- Persist the current FRACTION alongside our base/applied factor. The
        -- official health save stores current HP against the (reset) base max,
        -- so without the fraction a half-health scaled boss would silently heal.
        health = Health.serialize(self.contrib, health),
        base_max = self.base_max,
        bwb_health_factor = self:BWBHealthFactor() or self.bwb_health_factor,
        announced = self.announced,
        reward_given = self.reward_given,
        double_death_loot = self.double_death_loot,
        death_loot_closed = self.death_loot_closed,
    }
end

function AscensionBoss:OnLoad(data)
    if data == nil then
        return
    end
    if self.base_max == nil then
        self.base_max = data.base_max
    end
    if self.encounter ~= nil and data.encounter ~= nil then
        self.encounter:deserialize(data.encounter)
    end
    if data.health ~= nil then
        Health.deserialize(self.contrib, data.health)
        -- Older records did not store the BWB ownership marker.
        self.bwb_health_loaded = data.bwb_health_factor or (self:BWBHealthFactor() and 1)
        -- DEFER the restore: the official health component may not have applied
        -- its saved current HP / reset its base max yet. The next Update or
        -- RefreshHealth performs the exactly-once restore from the saved
        -- fraction, under the legitimate max/penalty rules (never revives).
        if self.contrib.saved_fraction ~= nil then
            self.health_restore_pending = true
        end
    end
    self.announced = data.announced == true
    self.reward_given = data.reward_given == true
    self.double_death_loot = data.double_death_loot
    self.death_loot_closed = data.death_loot_closed == true
        or data.double_death_loot ~= nil
        or self.announced
        or self.reward_given
    self.death_loot_seen = nil
    self._death_handled = self.announced or self.reward_given
    -- A confirmed lock restored from the save drives health/damage immediately;
    -- an unknown cave handshake must NOT downscale it back to live 0-growth.
    self:SyncDamageMultiplier()
end

function AscensionBoss:OnEntitySleep()
    -- SUSPEND keeps the confirmed lock and arms a relative quiet window; it must
    -- not reroll day/stage/n/growth merely because the entity slept.
    if self.encounter ~= nil then
        self.encounter:suspend(GetTime())
    end
end

function AscensionBoss:OnEntityWake()
    if self.encounter ~= nil and self.encounter.state == "ended" then
        self.encounter = self:MakeEncounter()
    end
    self:SyncDamageMultiplier()
end

function AscensionBoss:OnRemoveFromEntity()
    if self.release_death_loot then
        self.release_death_loot()
        self.release_death_loot = nil
    end
    if self.update_task ~= nil then
        self.update_task:Cancel()
        self.update_task = nil
    end
    if self.health_task ~= nil then
        self.health_task:Cancel()
        self.health_task = nil
    end
    if self.encounter ~= nil then
        self.encounter:on_remove(GetTime())
    end
    self:RemoveDamageMultiplier()
end

return AscensionBoss
