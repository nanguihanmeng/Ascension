-- Ascension component: ascension_world (server-authoritative world progression).
--
-- Owns: the world progression state machine, the shard budgets (global entity /
-- FX caps), the placement/spawn RATE budget, the optional event runtime wiring
-- (master coordinator + local shard executor), and the master -> shard summary.
-- It NEVER writes global TUNING and never wraps official callbacks.
--
-- Canonical role (verified against the official world prefab):
--   * the MASTER SHARD is `TheWorld.ismastershard` (== ismastersim and not
--     TheShard:IsSecondary()) - NOT `GetIsMasterSimulation`, because every
--     shard runs its own authoritative simulation;
--   * the official world state stores 0-based `cycles`; the UI day is cycles + 1;
--   * only the master shard produces a canonical summary; a summary is accepted
--     ONLY from the canonical master sender (SHARDID.MASTER), never from "any
--     shard that is not me";
--   * a cave starts UNKNOWN and adopts the master summary (never inventing
--     progress) via a bounded 1,2,5,10s handshake retry.
--
-- This file is loaded in the ENGINE global environment: `GLOBAL` is only a mod
-- sandbox construct, so the namespaced runtime is fetched via _G/rawget rather
-- than a bare `GLOBAL`.

local EngineWorld = require("ascension.engine.world")
local budgets = require("ascension.budgets")

-- Optional modules are pcall-guarded: a missing / not-yet-assembled module must
-- leave the world component running rather than crash the load.
local ok_optional, Optional = pcall(require, "ascension.engine.world_events_runtime")
if not ok_optional then
    Optional = nil
end
local ok_rate, RateBudget = pcall(require, "ascension.engine.rate_budget")
if not ok_rate then
    RateBudget = nil
end
local ok_loc, Localization = pcall(require, "ascension.localization")
if not ok_loc then
    Localization = nil
end
local ok_compat, Compat = pcall(require, "ascension.compat")
if not ok_compat then
    Compat = nil
end
local ok_ordinary, Ordinary = pcall(require, "ascension.engine.enemy_growth")
if not ok_ordinary then
    Ordinary = nil
end

local function env()
    return rawget(_G, "GLOBAL") or _G
end

local function ascension_runtime()
    local e = env()
    return e and rawget(e, "ascension_runtime") or nil
end

local function engine_global(name)
    local e = env()
    return e and rawget(e, name) or nil
end

local AscensionWorld = Class(function(self, inst)
    self.inst = inst
    self.config = nil
    self.world = nil
    self.is_master = false
    self.task = nil
    self.last_day = nil
    self.ready = false

    -- Global (per-shard) CAPACITY budgets. Entity and FX caps are NOT multiplied
    -- by the number of bosses: one shard, one budget. These stay exactly the
    -- documented 32 / 64 leases; the rate ceiling is a SEPARATE budget below.
    self.entity_budget = budgets.new({ global_cap = 32, per_owner_cap = 32 })
    self.fx_budget = budgets.new({ global_cap = 64, per_owner_cap = 64 })

    -- RATE budget: the time dimension (8 queries/s, 4 of our spawns/s). This is
    -- NEVER a capacity budget and never replaces entity_budget.
    self.rate = (RateBudget ~= nil) and RateBudget.new() or nil

    -- The optional event runtime is constructed lazily in OnInit, and only when
    -- the config actually enables events and no known conflict disables them.
    self.optional = nil
    self.optional_pending = true
    self.ordinary_manager = nil
    self.last_announce_cap = false
    self.handshake_attempts = 0
    self.handshake_next = nil
    self.handshake_connected = false
    self.handshake_needs_summary = true
    self.boss_proximity = {}
    self.boss_query_cursor = 0
end)

--- Verified master-shard role from the official world/shard API.
function AscensionWorld:ComputeMasterRole()
    local world = engine_global("TheWorld")
    if world ~= nil and world.ismastershard ~= nil then
        return world.ismastershard == true
    end
    local shard = engine_global("TheShard")
    if shard ~= nil and shard.IsSecondary ~= nil then
        return shard:IsSecondary() ~= true
    end
    return false
end

function AscensionWorld:IsMaster()
    return self.is_master == true
end

function AscensionWorld:GetWorldDay()
    if self.world == nil then
        return nil
    end
    return self.world.world_day
end

--- Canonical master shard id from the official SHARDID table. Verified value is
-- "1"; the literal is only a last-resort fallback, never an invented identity.
function AscensionWorld:MasterShardId()
    local id = engine_global("SHARDID")
    if type(id) == "table" and id.MASTER ~= nil then
        return tostring(id.MASTER)
    end
    return "1"
end

function AscensionWorld:SelfShardId()
    local shard = engine_global("TheShard")
    if shard ~= nil and shard.GetShardId ~= nil then
        local ok, id = pcall(shard.GetShardId, shard)
        if ok then
            return tostring(id)
        end
    end
    return self.is_master and self:MasterShardId() or "cave"
end

--------------------------------------------------------------------------
-- lifecycle
--------------------------------------------------------------------------

function AscensionWorld:ShouldEnableOptional(runtime)
    if Optional == nil or self.config == nil then
        return false
    end
    if self.config.enabled == false then
        return false
    end
    if not (self.config.invasions == true or self.config.fullmoon == true) then
        return false
    end
    local res = (runtime ~= nil and runtime.compat_resolution) or nil
    if res == nil and runtime ~= nil and runtime.compat ~= nil and Compat ~= nil then
        res = runtime.compat.resolve(runtime.enabled_mods or {})
    end
    if res ~= nil and Compat ~= nil and Compat.is_disabled(res, "events") then
        return false
    end
    return true
end

function AscensionWorld:OnInit()
    if self.ready then
        return
    end
    local runtime = ascension_runtime()
    if runtime == nil or runtime.config_effective == nil then
        self.ready = false
        print("[Ascension] ascension_world: no effective config; world component idle")
        return
    end
    self.config = runtime.config_effective
    self.is_master = self:ComputeMasterRole()
    self.world = EngineWorld.new(self.config, {
        log = function(m)
            print(m)
        end,
        is_master = self.is_master,
    })
    self.ready = true

    -- Seed the current day immediately (official state is 0-based `cycles`;
    -- UI day = cycles + 1) so a LOADED world does not report day 1 until the
    -- first periodic tick. Adoption therefore starts on the real day.
    local live = TheWorld
    local cycles = live ~= nil and live.state ~= nil and live.state.cycles or nil
    if type(cycles) == "number" and cycles + 1 > 1 then
        self.world:on_world_day(cycles + 1)
    end

    self:InstallOrdinary(runtime)
    self:InstallOptional(runtime)

    if self.inst ~= nil and self.inst.DoPeriodicTask ~= nil then
        self.task = self.inst:DoPeriodicTask(1.0, function()
            self:Tick()
        end)
    end

    -- The master broadcasts the current summary a moment after startup so a
    -- LATE-STARTING cave gets it. A cave instead runs the bounded handshake in
    -- the optional runtime (1,2,5,10s retry), so no one-shot "3s and hope" is
    -- used any more.
    if self.inst ~= nil and self.inst.DoTaskInTime ~= nil and self.is_master then
        self.inst:DoTaskInTime(3.0, function()
            self:BroadcastSummary(nil)
        end)
    end
end

--- Wire the ordinary-creature manager ONCE, only when the module exists.
-- No API is fabricated: an absent module logs "assembly pending" instead.
function AscensionWorld:InstallOrdinary(runtime)
    if Ordinary == nil or Ordinary.new_manager == nil then
        print("[Ascension] ordinary growth: assembly pending (module not present)")
        return false
    end
    if self.inst == nil then
        return false
    end
    local res = (runtime ~= nil and runtime.compat_resolution) or nil
    local deps = {
        log = function(m)
            print(m)
        end,
    }
    if Compat ~= nil then
        deps.is_disabled = function(name)
            local r = res
            if r == nil and runtime ~= nil and runtime.compat ~= nil then
                r = runtime.compat.resolve(runtime.enabled_mods or {})
            end
            return r ~= nil and Compat.is_disabled(r, name) or false
        end
    end
    local ok, mgr = pcall(Ordinary.install_into_world, self.inst, self.config, deps)
    if ok and mgr ~= nil then
        self.ordinary_manager = mgr
        return true
    end
    print("[Ascension] ordinary growth: install failed; assembly pending")
    return false
end

--- Compute the effective optional flag and construct the runtime object.
function AscensionWorld:InstallOptional(runtime)
    if Optional == nil then
        print("[Ascension] optional events: assembly pending (module not present)")
        self.optional_pending = true
        return false
    end
    if not self:ShouldEnableOptional(runtime) then
        self.optional = nil
        self.optional_pending = false
        return false
    end
    local net = runtime ~= nil and runtime.optional_net or nil
    self.optional = Optional.new({
        runtime = runtime,
        config = self.config,
        net = net,
        is_master = self.is_master,
        shard_id = self:SelfShardId(),
        master_id = self:MasterShardId(),
        now = function()
            return self:Now()
        end,
        engine = self:BuildEngineAdapter(),
        budget = self.entity_budget,
        rate = self.rate,
        request_summary = function()
            self:TickHandshake()
        end,
        peer_available = function(shardid)
            return self:PeerAvailable(shardid)
        end,
        log = function(m)
            print(m)
        end,
    })
    -- modmain installs the adapter before world construction; missing delivery
    -- remains an explicit unavailable state, never a simulated event success.
    self.optional_pending = (net == nil)
    if net == nil then
        print("[Ascension] optional events: runtime built; networking PENDING (Optional.install_rpc not yet called)")
    end
    -- Consume any save data that arrived BEFORE OnInit built the runtime.
    if self._pending_optional ~= nil and type(self.optional.deserialize) == "function" then
        pcall(self.optional.deserialize, self.optional, self._pending_optional)
        self._pending_optional = nil
    end
    -- Publish the runtime on the world entity so the event brain can consult
    -- target eligibility without a new global.
    if self.inst ~= nil then
        self.inst.ascension_optional = self.optional
    end
    return true
end

function AscensionWorld:Now()
    local fn = engine_global("GetTime")
    if type(fn) == "function" then
        return fn()
    end
    return 0
end

function AscensionWorld:PeerAvailable(shardid)
    if shardid == nil then
        return nil
    end
    local fn = engine_global("Shard_IsWorldAvailable")
    if type(fn) == "function" then
        local ok, res = pcall(fn, shardid)
        if ok then
            return res == true
        end
    end
    local cf = engine_global("Shard_GetConnectedShards")
    if type(cf) == "function" then
        local ok, list = pcall(cf)
        if ok and type(list) == "table" then
            for id in pairs(list) do
                if tostring(id) == tostring(shardid) then
                    return true
                end
            end
            return false
        end
    end
    return nil
end

function AscensionWorld:GetMechanicsStage()
    if self.world == nil then
        return 1
    end
    return self.world:mechanics_stage()
end

function AscensionWorld:GetGrowth()
    if self.world == nil then
        return nil
    end
    return self.world:growth()
end

function AscensionWorld:CanStartEvent()
    if self.world == nil then
        return false
    end
    return self.world:can_start_event()
end

--- Bounded geometry descriptor for the M3 boss assembly (wired later). Always
-- the documented radius <= 30 with filtered tags; never an unlimited scan.
function AscensionWorld:QueryGeometry()
    if self.rate ~= nil and self.rate.QueryGeometry ~= nil then
        return self.rate:QueryGeometry()
    end
    return { radius = 30, tags = {}, max_results = 0 }
end

--- The shared rate budget, exposed so the M3 boss assembly can gate its own
-- placement/queries through the SAME documented ceilings (8/s, 4/s).
function AscensionWorld:GetRateBudget()
    return self.rate
end

--------------------------------------------------------------------------
-- player snapshot (bounded, age in DAYS via the official age component)
--------------------------------------------------------------------------

--- Whether a userid currently refers to an eligible (age >= 7 days, alive,
--- present) player. Bounded: only the local AllPlayers table is read.
function AscensionWorld:IsPlayerEligible(userid)
    if userid == nil then
        return false
    end
    local list = self:SnapshotPlayers()
    for _, p in ipairs(list) do
        if p.id == tostring(userid) then
            return p.valid ~= false and not p.ghost and not p.near_boss
        end
    end
    return false
end

function AscensionWorld:SnapshotPlayers()
    local out = {}
    local players = engine_global("AllPlayers")
    if type(players) ~= "table" then
        return out
    end
    local shard = self:SelfShardId()
    local n = 0
    for _, p in pairs(players) do
        if n >= 16 then
            break
        end
        n = n + 1
        local id = p.userid or (p.Network ~= nil and p.Network.name)
        if id ~= nil then
            local age_days = 0
            local age = p.components and p.components.age
            if age ~= nil and type(age.GetAgeInDays) == "function" then
                local ok, d = pcall(age.GetAgeInDays, age)
                if ok and type(d) == "number" then
                    age_days = d
                end
            end
            local ghost = false
            if type(p.HasTag) == "function" then
                ghost = p:HasTag("playerghost") == true
            end
            local limbo = false
            if type(p.IsInLimbo) == "function" then
                local ok, v = pcall(p.IsInLimbo, p)
                limbo = ok and v == true
            end
            out[#out + 1] = {
                id = tostring(id),
                age_days = age_days,
                ghost = ghost,
                limbo = limbo,
                shard = shard,
                valid = not limbo,
                near_boss = self:PlayerBossBlocked(tostring(id), p),
            }
        end
    end
    return out
end

--------------------------------------------------------------------------
-- engine adapter for the optional runtime (all calls guarded by the runtime)
--------------------------------------------------------------------------

function AscensionWorld:_EnginePlayer(userid)
    local players = engine_global("AllPlayers")
    if type(players) ~= "table" then
        return nil
    end
    for _, p in pairs(players) do
        local id = p.userid or (p.Network ~= nil and p.Network.name)
        if id ~= nil and tostring(id) == tostring(userid) then
            return p
        end
    end
    return nil
end

function AscensionWorld:BuildEngineAdapter()
    local self_ = self
    return {
        now = function()
            return self_:Now()
        end,
        get_players = function()
            return self_:SnapshotPlayers()
        end,
        target_position = function(userid)
            local p = self_:_EnginePlayer(userid)
            if p == nil or p.Transform == nil or p.Transform.GetWorldPosition == nil then
                return nil
            end
            local x, y, z = p.Transform:GetWorldPosition()
            return { x = x, z = z }
        end,
        point_valid = function(x, z)
            return self_:PointValid(x, z)
        end,
        entities_near = function(x, z, radius, tags, max_results)
            return self_:EntitiesNear(x, z, radius, tags, max_results)
        end,
        spawn_prefab = function(name)
            local fn = engine_global("SpawnPrefab")
            if type(fn) ~= "function" then
                return nil
            end
            local ok, inst = pcall(fn, name)
            if ok then
                return inst
            end
            return nil
        end,
        place = function(inst, x, z)
            if inst ~= nil and inst.Transform ~= nil and inst.Transform.SetPosition ~= nil then
                pcall(inst.Transform.SetPosition, inst.Transform, x, 0, z)
            end
        end,
        remove = function(inst)
            if inst ~= nil and type(inst.Remove) == "function" then
                pcall(inst.Remove, inst)
            end
        end,
        suppress_growth = function(inst)
            local world = engine_global("TheWorld")
            local mgr = world ~= nil and world.ordinary_manager or nil
            if mgr ~= nil and type(mgr.unregister) == "function" then
                pcall(mgr.unregister, mgr, inst)
            end
        end,
        set_brain = function(inst)
            if inst == nil then
                return false
            end
            local ok, brainfn = pcall(require, "brains/ascension_eventbrain")
            if
                ok
                and (type(brainfn) == "function" or type(brainfn) == "table")
                and type(inst.SetBrain) == "function"
            then
                inst.ascension_event_home = inst:GetPosition()
                return pcall(inst.SetBrain, inst, brainfn)
            end
            return false
        end,
        on_remove = function(inst, fn)
            if inst ~= nil and type(inst.ListenForEvent) == "function" then
                pcall(inst.ListenForEvent, inst, "onremove", fn)
            end
        end,
        on_combat = function(inst, fn)
            if inst ~= nil and type(inst.ListenForEvent) == "function" then
                inst:ListenForEvent("attacked", function(_, data)
                    fn(data and data.attacker, true)
                end)
                inst:ListenForEvent("onhitother", function(_, data)
                    fn(data and data.target, false)
                end)
            end
        end,
        announce = function(kind, msg, info)
            if kind == "warning" then
                self_:AnnounceEvent(msg)
            elseif kind == "start" then
                self_:AnnounceEvent(msg)
            end
        end,
        announce_local = function(msg)
            local net = engine_global("TheNet")
            if net ~= nil and type(net.Announce) == "function" then
                pcall(net.Announce, net, msg)
            else
                print("[Ascension] " .. tostring(msg))
            end
        end,
        talk = function(player, msg)
            local talker = player ~= nil and player.components and player.components.talker or nil
            if talker ~= nil and type(talker.Say) == "function" then
                pcall(talker.Say, talker, msg)
                return true
            end
            return nil
        end,
    }
end

--- Terrain / base / physics clearance check for a candidate spawn point. The
--- point must be passable ground (not ocean, not a wall/boat/structure blob).
-- When the official helpers are unavailable we REFUSE: we never force-spawn on
-- an unverified tile and never delete / teleport anything to make room.
function AscensionWorld:PointValid(x, z)
    local world = engine_global("TheWorld")
    local map = world ~= nil and world.Map or nil
    if map == nil then
        return false
    end
    if type(map.IsOceanAtPoint) == "function" then
        local ok, ocean = pcall(map.IsOceanAtPoint, map, x, 0, z)
        if ok and ocean == true then
            return false
        end
    end
    if type(map.IsPassableAtPoint) == "function" then
        local ok, passable = pcall(map.IsPassableAtPoint, map, x, 0, z)
        if ok and passable ~= true then
            return false
        end
    end
    -- Bounded clearance: no structures / walls / boats within a small radius.
    -- An unverifiable clearance (no bounded query available) refuses the point.
    local hits = self:EntitiesNear(x, z, 4, { "structure", "wall" }, 1)
    if hits == nil then
        return false
    end
    if #hits > 0 then
        return false
    end
    return true
end

--- Bounded, tag-filtered nearby query (radius <= 30). NEVER a world scan; it
-- always uses the official bounded FindEntities with a tag filter. Returns nil
-- when the engine query helper is unavailable so callers refuse rather than
-- assume an empty world.
function AscensionWorld:EntitiesNear(x, z, radius, tags, max_results)
    if radius == nil or radius > 30 then
        return nil
    end
    local sim = engine_global("TheSim")
    if sim == nil or type(sim.FindEntities) ~= "function" then
        return nil
    end
    -- tags are alternatives (a wall OR a structure), never must-have-all.
    local ok, list = pcall(sim.FindEntities, sim, x, 0, z, radius, nil, { "INLIMBO", "FX", "DECOR" }, tags)
    if not ok or type(list) ~= "table" then
        return nil
    end
    local out = {}
    for i = 1, #list do
        if max_results ~= nil and #out >= max_results then
            break
        end
        out[#out + 1] = list[i]
    end
    return out
end

--- Bounded "an active boss is near the event area" gate. Checked by the
--- coordinator BEFORE creating an event; consumes a REAL query token. When the
--- engine query helper is unavailable it returns false (never blocks on an
--- unverifiable check).
function AscensionWorld:PlayerBossBlocked(id, player)
    local cache = self.boss_proximity[id]
    if cache == nil or self:Now() - cache.at > 5 then
        return true
    end
    if player == nil or player.Transform == nil then
        return true
    end
    local x, _, z = player.Transform:GetWorldPosition()
    if (x - cache.x) ^ 2 + (z - cache.z) ^ 2 > 100 then
        return true
    end
    return cache.blocked
end

function AscensionWorld:BossNearby()
    local all = engine_global("AllPlayers")
    if type(all) ~= "table" then
        return true
    end
    local players, seen = {}, {}
    for _, p in ipairs(all) do
        if #players >= 16 then
            break
        end
        if p.userid ~= nil and p.Transform ~= nil and not (p.HasTag and p:HasTag("playerghost")) then
            players[#players + 1] = p
            seen[tostring(p.userid)] = true
        end
    end
    for id in pairs(self.boss_proximity) do
        if not seen[id] then
            self.boss_proximity[id] = nil
        end
    end
    if #players == 0 then
        return false
    end
    -- At most four real queries each one-second world tick, rotating over all
    -- eligible players; the same shard rate object is shared with Boss casts.
    for _ = 1, math.min(4, #players) do
        self.boss_query_cursor = self.boss_query_cursor % #players + 1
        local p = players[self.boss_query_cursor]
        if self.rate == nil or not self.rate:TryQuery("ascension-boss-gate", self:Now()) then
            break
        end
        local x, _, z = p.Transform:GetWorldPosition()
        local hits = self:EntitiesNear(x, z, 30, { "epic", "boss" })
        local blocked = hits == nil
        for _, b in ipairs(hits or {}) do
            local comp = b.components and b.components.combat
            local h = b.components and b.components.health
            if comp ~= nil and comp.target ~= nil and not (h and h.IsDead and h:IsDead()) then
                blocked = true
                break
            end
        end
        self.boss_proximity[tostring(p.userid)] = { at = self:Now(), x = x, z = z, blocked = blocked }
    end
    for _, p in ipairs(players) do
        if self:PlayerBossBlocked(tostring(p.userid), p) then
            return true
        end
    end
    return false
end

function AscensionWorld:AnnounceEvent(msg)
    local net = engine_global("TheNet")
    if net ~= nil and type(net.Announce) == "function" then
        pcall(net.Announce, net, msg)
    else
        print("[Ascension] " .. tostring(msg))
    end
end

--------------------------------------------------------------------------
-- tick
--------------------------------------------------------------------------

function AscensionWorld:Tick()
    if not self.ready or TheWorld == nil then
        return
    end
    self:TickHandshake()
    local cycles = TheWorld.state ~= nil and TheWorld.state.cycles or nil
    if type(cycles) ~= "number" then
        return
    end
    -- Official world state stores 0-based `cycles`; the UI day is cycles + 1.
    local day = cycles + 1
    if day < 1 then
        day = 1
    end
    local advanced = self.world:on_world_day(day)
    if advanced and self.is_master then
        self:BroadcastSummary(nil)
    elseif advanced then
        -- cave: re-ask for the canonical summary when the day changes
        self:RequestSummary()
    end
    if advanced then
        local should, stage = self.world:should_announce()
        if should then
            self:AnnounceStage(stage)
        end
        self:TickCap(day)
    end

    -- Ordinary manager owns its own bounded rotation.
    if self.ordinary_manager ~= nil and type(self.ordinary_manager.update) == "function" then
        local ok, g = pcall(self.world.growth, self.world)
        pcall(self.ordinary_manager.update, self.ordinary_manager, self:Now(), ok and g or 0)
    end

    self:TickOptional(day)
end

-- Canonical-state recovery is a world service, including when optional events
-- are disabled. Never discard the last confirmed growth just for a reconnect;
-- new events separately require an actual connected master.
function AscensionWorld:TickHandshake()
    if self.is_master or self.world == nil then
        return
    end
    local connected = self:PeerAvailable(self:MasterShardId())
    if connected ~= self.handshake_connected then
        self.handshake_connected = connected
        self.handshake_attempts, self.handshake_next = 0, nil
        self.handshake_needs_summary = true
    end
    if connected and self.world.known and not self.handshake_needs_summary then
        return
    end
    local now = self:Now()
    if self.handshake_next ~= nil and now < self.handshake_next then
        return
    end
    self:RequestSummary()
    local delays = { 1, 2, 5, 10 }
    self.handshake_attempts = self.handshake_attempts + 1
    self.handshake_next = now + delays[math.min(self.handshake_attempts, #delays)]
end

function AscensionWorld:TickOptional(day)
    local opt = self.optional
    if opt == nil or not opt.enabled then
        return
    end
    -- Until the assembly job calls Optional.install_rpc (added to modmain later),
    -- there is no delivery path; the runtime is constructed but NOT activated.
    if self.optional_pending then
        return
    end
    local fullmoon = TheWorld.state ~= nil and TheWorld.state.isfullmoon == true
    local boss_nearby = self:BossNearby()
    local players = self:SnapshotPlayers()
    local target = opt.executor ~= nil and opt.executor.target or nil
    local target_valid = nil
    if target ~= nil then
        target_valid = self:IsPlayerEligible(target)
    end
    local any_valid = #players > 0
    pcall(opt.tick, opt, self:Now(), {
        day = day,
        canonical_known = self.world:can_start_event(),
        adoption_start_day = self.world.adoption_start_day,
        fullmoon = fullmoon,
        boss_nearby = boss_nearby,
        players = players,
        target_valid = target_valid,
        any_player_valid = any_valid,
    })
end

function AscensionWorld:AnnounceStage(stage)
    local msg
    if Localization ~= nil then
        local lang = self.config and self.config.language or "zh"
        msg = Localization.message(
            lang,
            "stage_announce",
            { Localization.stage_label(lang, stage), self:_StageFirst(stage), self:_StageLast(stage) }
        )
    end
    if msg == nil then
        msg = string.format("Ascension: world ascends to stage W%d", stage)
    end
    self:AnnounceEvent(msg)
end

function AscensionWorld:_StageFirst(stage)
    local C = ascension_runtime()
    C = C and C.constants or nil
    if C ~= nil and C.STAGES ~= nil and C.STAGES[stage] ~= nil then
        return C.STAGES[stage].first
    end
    return 1
end

function AscensionWorld:_StageLast(stage)
    local C = ascension_runtime()
    C = C and C.constants or nil
    if C ~= nil and C.STAGES ~= nil and C.STAGES[stage] ~= nil then
        return C.STAGES[stage].last
    end
    return 1
end

--- Master-only, once, day-1000 ceiling notice. Durable via the world save.
function AscensionWorld:TickCap(day)
    if not self.is_master then
        return
    end
    if self.last_announce_cap then
        return
    end
    if day < 1000 then
        return
    end
    local msg
    if Localization ~= nil then
        local lang = self.config and self.config.language or "zh"
        msg = Localization.world_cap_message(lang)
    end
    if msg ~= nil then
        self.last_announce_cap = true
        self:AnnounceEvent(msg)
    end
end

--- Per-player join summary. Uses the player's own talker when available, and a
-- single local notice otherwise - never a global broadcast spam.
function AscensionWorld:JoinSummary(player)
    local opt = self.optional
    local stage = self:GetMechanicsStage()
    local day = self:GetWorldDay() or 1
    if opt ~= nil and type(opt.join_summary) == "function" then
        return opt:join_summary(player, stage, day)
    end
    local msg = string.format("Ascension: %s (day %d)", tostring(stage), day)
    return msg
end

--------------------------------------------------------------------------
-- canonical summary (master authoritative)
--------------------------------------------------------------------------

--- Broadcast the canonical summary to other shards. `target_shard` nil means
-- all shards. Fails LOUDLY (returns false + records status).
function AscensionWorld:BroadcastSummary(target_shard)
    if self.world == nil or not self.is_master then
        return false
    end
    local runtime = ascension_runtime()
    local rpc = runtime and runtime.rpc_summary or nil
    local send = engine_global("SendModRPCToShard")
    if rpc == nil or type(send) ~= "function" then
        if runtime ~= nil then
            runtime.rpc_summary_status = "unavailable"
        end
        return false
    end
    -- Explicit primitive positional args only: the shard serializer must not be
    -- handed an arbitrary Lua table.
    send(rpc, target_shard, self.world:summary_args())
    if runtime ~= nil then
        runtime.rpc_summary_status = "sent"
    end
    return true
end

--- A non-master shard asks the master for the current canonical summary.
function AscensionWorld:RequestSummary()
    if self.world == nil or self.is_master then
        return false
    end
    local runtime = ascension_runtime()
    local rpc = runtime and runtime.rpc_request or nil
    local send = engine_global("SendModRPCToShard")
    if rpc == nil or type(send) ~= "function" then
        return false
    end
    send(rpc, nil, self:SelfShardId())
    return true
end

--- Handler for an incoming summary. Only a genuine secondary shard adopts, and
--- ONLY when the sender is the canonical master shard - a summary from any other
--- (non-self) shard is refused rather than trusted.
function AscensionWorld:OnShardSummary(shardid, ...)
    if self.world == nil or self.is_master then
        return false
    end
    if shardid == nil then
        return false
    end
    if tostring(shardid) ~= tostring(self:MasterShardId()) then
        return false
    end
    local ok = self.world:apply_summary_args(true, ...)
    if ok then
        self.handshake_attempts, self.handshake_next = 0, nil
        self.handshake_connected = self:PeerAvailable(self:MasterShardId())
        self.handshake_needs_summary = false
    end
    if ok and self.optional ~= nil and type(self.optional.on_summary_applied) == "function" then
        self.optional:on_summary_applied()
    end
    return ok
end

--- Handler for a summary REQUEST from another shard. The master replies directly
-- to the requesting shard with the current canonical summary.
function AscensionWorld:OnShardRequest(shardid, ...)
    if self.world == nil or not self.is_master or shardid == nil then
        return false
    end
    return self:BroadcastSummary(shardid)
end

--------------------------------------------------------------------------
-- Budget leases (called by ascension_boss)
--------------------------------------------------------------------------

function AscensionWorld:LeaseFX(owner, key)
    return self.fx_budget:acquire(owner, key, 1)
end

function AscensionWorld:LeaseEntity(owner, key)
    return self.entity_budget:acquire(owner, key, 1)
end

function AscensionWorld:ReleaseOwner(owner)
    self.fx_budget:release_owner(owner)
    self.entity_budget:release_owner(owner)
end

function AscensionWorld:BudgetStats()
    return {
        fx_total = self.fx_budget.total,
        entity_total = self.entity_budget.total,
        fx_cap = self.fx_budget.global_cap,
        entity_cap = self.entity_budget.global_cap,
        rate = self.rate ~= nil and self.rate:stats() or nil,
    }
end

--------------------------------------------------------------------------
-- persistence
--------------------------------------------------------------------------

function AscensionWorld:OnSave()
    if self.world == nil then
        return nil
    end
    local data = {
        world = self.world:serialize(),
        announce_cap = self.last_announce_cap,
    }
    if self.optional ~= nil and type(self.optional.serialize) == "function" then
        data.optional = self.optional:serialize()
    end
    return data
end

function AscensionWorld:OnLoad(data)
    if data == nil or data.world == nil then
        return
    end
    if self.world == nil then
        return
    end
    self.world:deserialize(data.world)
    self.last_announce_cap = data.announce_cap == true
    -- The optional runtime may not exist yet (OnInit runs after a load on some
    -- builds). Restore now when it does, otherwise defer until OnInit builds it.
    if data.optional ~= nil then
        if self.optional ~= nil and type(self.optional.deserialize) == "function" then
            pcall(self.optional.deserialize, self.optional, data.optional)
            self._pending_optional = nil
        else
            self._pending_optional = data.optional
        end
    end
end

function AscensionWorld:OnRemoveFromEntity()
    if self.task ~= nil then
        self.task:Cancel()
        self.task = nil
    end
    if self.optional ~= nil and type(self.optional.cleanup) == "function" then
        pcall(self.optional.cleanup, self.optional)
    end
end

return AscensionWorld
