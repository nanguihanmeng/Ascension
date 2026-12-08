-- Ascension engine module: OPTIONAL event runtime adapter + shard wiring.
-- Lua 5.1 compatible. No engine global is required at load: every engine call
-- is injected through a small `engine` adapter and the shard network through a
-- `net` object built by `Optional.install_rpc`. No globals are written.
--
-- WHAT THIS IS
--   The runtime half of the optional invasion / full-moon system. It glues the
--   pure state machines in `ascension.world_events` to a real shard:
--     * a master Coordinator (one global slot, day rules, one event id) and a
--       local shard Executor (the wave lifecycle), owned together by ONE object;
--     * a real shard RPC protocol over AddShardModRPCHandler / SendModRPCToShard
--       (primitive positional args only, never an arbitrary Lua table) with a
--       prepare / ack / done / cancel flow;
--     * a bounded handshake retry schedule (1,2,5,10s) that keeps asking the
--       canonical master for a summary until the shard is known AND the shard
--       network is connected, pausing events while a peer is down;
--     * placement + spawn rate limiting through `ascension.engine.rate_budget`
--       so no call is ever made outside the documented per-second ceiling;
--     * durable v2 save/load of the coordinator + executor (relative clocks,
--       tokens, tombstones) so a restart can never double-spawn a wave.
--
-- HONESTY
--   This module is the runtime adapter that an ASSEMBLY job activates with a
--   single `Optional.install_rpc(modenv, runtime)` call. Until that assembly
--   call is added to modmain (NOT edited by this job) the runtime is constructed
--   but reports `pending` and never claims the feature works. NO native spawn,
--   shard delivery, client view or save-reload behaviour is proven offline.
--
-- PUBLIC SURFACE
--   Optional.install_rpc(modenv, runtime) -> net adapter (registers handlers)
--   Optional.new(opts)                    -> runtime state machine
--   Optional.enabled(config, opts)        -> whether the runtime should exist
--   Optional.PROTOCOL_VERSION, Optional.CHANNELS, Optional.HANDSHAKE_RETRY

local events = require("ascension.world_events")
local localization = require("ascension.localization")
local RateBudget = require("ascension.engine.rate_budget")

-- Lua 5.1 exposes the global `unpack`.
local unpack = table.unpack or unpack

local M = {}

M.NAMESPACE = "ascension"
M.PROTOCOL_VERSION = 2
M.OWNER = "ascension-event"

-- Shard->shard channels owned by the optional system. The canonical summary
-- channels ("summary"/"request") stay owned by the world component.
M.CHANNELS = { "event", "ack", "commit", "cancel", "done", "settled", "heartbeat" }

-- Bounded remote-eligibility heartbeat cadence / staleness (seconds). The master
-- only ever picks a target/shard from a FRESH heartbeat; a stale or silent shard
-- pauses (its players are dropped from eligibility, never guessed).
M.HEARTBEAT_INTERVAL = 2
M.HEARTBEAT_STALE = 5

-- Bounded handshake retry cadence (seconds). The last entry is reused as the
-- steady-state cadence once the list is exhausted.
M.HANDSHAKE_RETRY = { 1, 2, 5, 10 }

-- Explicit bounded duration for the official werebeast transform. `werepig` is
-- NEVER spawned; an official `pigman` is spawned and transformed.
M.WERE_SECONDS = events.EVENT_LIFETIME

-- Bounded diagnostics cadence (seconds) so a malformed/foreign packet can never
-- flood the log.
M.DIAG_INTERVAL = 5

-- Bounded player snapshot size.
M.MAX_PLAYERS = 16

--------------------------------------------------------------------------
-- pure helpers
--------------------------------------------------------------------------

--- Wipe every loot source from a duck-typed lootdropper component. A tag alone
-- is NOT sufficient: the component's own fields/methods must be cleared.
function M.clear_loot(inst)
    local ld = inst ~= nil and inst.components and inst.components.lootdropper or nil
    if ld == nil then
        return false
    end
    if type(ld.SetLoot) == "function" then
        pcall(ld.SetLoot, ld, {})
    end
    ld.loot = {}
    if type(ld.SetChanceLootTable) == "function" then
        pcall(ld.SetChanceLootTable, ld, nil)
    end
    ld.chanceloottable = nil
    ld.randomloot = nil
    ld.numrandomloot = nil
    ld.chancerandomloot = nil
    ld.chanceloot = {}
    ld.ifnotchanceloot = nil
    ld.lootsetupfn = nil
    ld.droprecipeloot = false
    -- Seasonal DropLoot branches bypass the ordinary loot tables. Override
    -- only this owned unit's final spawn method, never a component prototype
    -- or a natural creature's drops.
    ld.SpawnLootPrefab = function()
        return nil
    end
    if type(ld.SetSpecialLoot) == "function" then
        pcall(ld.SetSpecialLoot, ld, nil)
    end
    ld.specialloot = nil
    return true
end

local function is_primitive(v)
    local t = type(v)
    return t == "number" or t == "string" or t == "boolean" or v == nil
end
M.is_primitive = is_primitive

--------------------------------------------------------------------------
-- network adapter
--------------------------------------------------------------------------

local Net = {}
Net.__index = Net

--- Register the shard RPC handlers and return the net adapter. Idempotent: a
-- second call for the same runtime returns the existing adapter.
function M.install_rpc(modenv, runtime)
    modenv = modenv or {}
    if runtime ~= nil and runtime.optional_net ~= nil then
        return runtime.optional_net
    end
    local net = setmetatable({
        modenv = modenv,
        runtime = runtime,
        registered = {},
        rpc_ids = {},
        handler = nil, -- set by the runtime: function(channel, shardid, ...)
        available = false,
    }, Net)

    local add = modenv.AddShardModRPCHandler
    local get = modenv.GetShardModRPC
    for _, ch in ipairs(M.CHANNELS) do
        if type(add) == "function" then
            local ok = pcall(add, M.NAMESPACE, ch, function(shardid, ...)
                if net.handler ~= nil then
                    net.handler(ch, shardid, ...)
                end
            end)
            net.registered[ch] = ok == true
        end
        if type(get) == "function" then
            local ok, id = pcall(get, M.NAMESPACE, ch)
            if ok then
                net.rpc_ids[ch] = id
            end
        end
    end
    net.available = type(modenv.SendModRPCToShard) == "function"
    if runtime ~= nil then
        -- The assembly job passes the shared `ascension_runtime` table (which has
        -- no packet dispatcher); the world later builds a Runtime that binds
        -- itself to this net. Only a real Runtime is bound here.
        runtime.optional_net = net
        if type(runtime.on_packet) == "function" then
            runtime.net = net
            net:bind(runtime)
        end
    end
    return net
end

--- Attach the runtime state machine so incoming packets are routed to it.
function Net:bind(runtime)
    self.runtime = runtime
    self.handler = function(channel, shardid, ...)
        return runtime:on_packet(channel, shardid, ...)
    end
end

function Net:send_ready()
    return self.available == true
end

function Net:self_shard_id()
    local shard = self.modenv.TheShard
    if shard ~= nil and type(shard.GetShardId) == "function" then
        local ok, id = pcall(shard.GetShardId, shard)
        if ok then
            return tostring(id)
        end
    end
    return nil
end

function Net:master_shard_id()
    local id = self.modenv.SHARDID
    if type(id) == "table" and id.MASTER ~= nil then
        return tostring(id.MASTER)
    end
    return "1"
end

function Net:connected_shards()
    local fn = self.modenv.Shard_GetConnectedShards
    if type(fn) ~= "function" then
        return nil
    end
    local ok, res = pcall(fn)
    if ok then
        return res
    end
    return nil
end

function Net:is_world_available(shardid)
    local fn = self.modenv.Shard_IsWorldAvailable
    if type(fn) ~= "function" then
        return nil
    end
    local ok, res = pcall(fn, shardid)
    if ok then
        return res
    end
    return nil
end

--- Whether `shardid` is currently reachable, or nil when the engine offers no
-- connectivity probe (unknown availability never blocks a local-only run).
function Net:peer_available(shardid)
    if shardid == nil then
        return nil
    end
    local avail = self:is_world_available(shardid)
    if avail ~= nil then
        return avail == true
    end
    local connected = self:connected_shards()
    if connected ~= nil and type(connected) == "table" then
        for id in pairs(connected) do
            if tostring(id) == tostring(shardid) then
                return true
            end
        end
        return false
    end
    return nil
end

--- Send a primitive-arg packet to one shard (nil target = broadcast). REFUSES
-- to serialise an arbitrary table: only primitive positional args are allowed.
function Net:broadcast(target_shard, channel, ...)
    if not self:send_ready() then
        return false, "no-send"
    end
    local id = self.rpc_ids[channel]
    if id == nil then
        -- fall back to the raw name (some mods pass the name table); still a
        -- primitive-safe send.
        id = M.NAMESPACE .. "." .. channel
    end
    local n = select("#", ...)
    local args = { ... }
    for i = 1, n do
        if not is_primitive(args[i]) then
            return false, "non-primitive-arg"
        end
    end
    local ok, err = pcall(self.modenv.SendModRPCToShard, id, target_shard, ...)
    if not ok then
        return false, tostring(err)
    end
    return true
end

M.Net = Net

--------------------------------------------------------------------------
-- runtime state machine
--------------------------------------------------------------------------

local Runtime = {}
Runtime.__index = Runtime

--- Whether the optional runtime should exist for a config.
-- cfg.enabled && (invasions or fullmoon) && the compat "events" module is not
-- disabled for this world.
function M.enabled(config, opts)
    opts = opts or {}
    if config == nil then
        return false
    end
    if config.enabled == false then
        return false
    end
    local has_events = config.invasions == true or config.fullmoon == true
    if not has_events then
        return false
    end
    if opts.compat_disabled == "events" then
        return false
    end
    if type(opts.is_disabled) == "function" and opts.is_disabled("events") == true then
        return false
    end
    return true
end

--- Build the runtime.
-- opts = {
--   runtime = <ascension_runtime>,      -- for config/budgets (optional)
--   config  = <effective config>,
--   net     = <net from install_rpc>,
--   is_master = bool,
--   shard_id  = string,
--   master_id = string (defaults SHARDID.MASTER or "1"),
--   now   = function() -> seconds,
--   clock = function() -> seconds (rate bucket; defaults to now),
--   engine = <adapter, see build below>,
--   budget = <world entity_budget for shared ownership leases>,
--   request_summary = function() end,       -- world-provided (cave handshake)
--   peer_available  = function(shardid) end, -- optional connectivity override
--   log = function(msg) end,
--   rng = function() -> [0,1),
-- }
function M.new(opts)
    opts = opts or {}
    local self = setmetatable({}, Runtime)
    self.runtime = opts.runtime
    self.config = opts.config or (opts.runtime and opts.runtime.config_effective)
    self.is_master = opts.is_master == true
    self.shard_id = tostring(opts.shard_id or "1")
    self.master_id = tostring(opts.master_id or (opts.net and opts.net:master_shard_id()) or "1")
    self.net = opts.net
    self.engine = opts.engine or {}
    self.budget = opts.budget
    self.log = opts.log
    self.now = opts.now or function()
        return 0
    end
    self.rng = opts.rng or function()
        return 0.5
    end
    self.request_summary = opts.request_summary
    self.peer_available = opts.peer_available
    self.language = (self.config and self.config.language) or "zh"

    self.rate = opts.rate or RateBudget.new({ clock = opts.clock or self.now })

    self.enabled = M.enabled(self.config, {
        is_disabled = opts.is_disabled,
        compat_disabled = opts.compat_disabled,
    })

    self.handshake = { known = self.is_master, attempts = 0, next_at = nil }
    self.peer_down = false
    self.warned = {} -- event_id -> warning count (bounded per event)
    self.opt_in = {} -- player id -> true (attacked our unit)
    self.remote = {} -- shardid -> { at = now, players = {...} }
    self.heartbeat_next = nil
    self.stats = { refused_events = 0, refused_spawns = 0, refused_queries = 0, refused_packets = 0 }
    self.last_diag = nil
    self.prepared = nil
    self.token_highwater = 0
    self.protocol_next = nil
    self.pending_done = nil
    self.last_finished = nil
    self.cancel_on_resume = false

    self.coordinator = events.new_coordinator({
        invasion_enabled = (self.config and self.config.invasions) == true,
        fullmoon_enabled = (self.config and self.config.fullmoon) == true,
        onboarding_days = self.config and self.config.onboarding_days or nil,
        now = self.now,
        route = function(action)
            return self:route(action)
        end,
    })
    self.executor = events.new_executor(self:executor_deps())

    if self.net ~= nil then
        self.net:bind(self)
    end
    return self
end

function Runtime:diag(msg)
    if self.log == nil then
        return
    end
    local now = self.now()
    if self.last_diag ~= nil and (now - self.last_diag) < M.DIAG_INTERVAL then
        return
    end
    self.last_diag = now
    self.log("[Ascension] optional: " .. tostring(msg))
end

--------------------------------------------------------------------------
-- engine adapter surface (all calls are guarded)
--------------------------------------------------------------------------

function Runtime:call(name, ...)
    local fn = self.engine[name]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c
end

--- Bounded, filtered entity query for the M3 boss assembly (wired later). The
-- real engine call runs ONLY when a real query token was obtained AND the engine
-- provides a bounded query; no unlimited scan is ever decorated as "limited".
function Runtime:query_entities(x, z, radius)
    local r, tags, maxn = RateBudget.query_geometry(radius)
    if r == nil then
        return nil, "radius"
    end
    local fn = self.engine.entities_near
    if type(fn) ~= "function" then
        return nil, "unavailable"
    end
    local now = self.now()
    if not self.rate:TryQuery(M.OWNER, now) then
        self.stats.refused_queries = self.stats.refused_queries + 1
        return nil, "rate"
    end
    local ok, res = pcall(fn, x, z, r, tags, maxn)
    if not ok or type(res) ~= "table" then
        return nil, "failed"
    end
    return res
end

function Runtime:QueryGeometry()
    return self.rate:QueryGeometry()
end

--------------------------------------------------------------------------
-- placement + spawn
--------------------------------------------------------------------------

local function wrap_angle(a)
    return a % (2 * math.pi)
end

--- Bounded placement search: at most `attempts` candidates, always in
-- [rmin, rmax] around the target, every candidate validated by the engine's
-- terrain/base/physics predicate. ONE real query token is spent per search.
-- Refuses (returns nil) rather than deleting / teleporting anything.
function Runtime:find_point(target, rmin, rmax, attempts)
    rmin = tonumber(rmin) or events.SPAWN_RMIN
    rmax = tonumber(rmax) or events.SPAWN_RMAX
    attempts = tonumber(attempts) or events.SPAWN_ATTEMPTS
    if rmax > RateBudget.QUERY_RADIUS then
        rmax = RateBudget.QUERY_RADIUS
    end
    if rmin > rmax then
        rmin = rmax
    end

    local now = self.now()
    local pos = self:call("target_position", target)
    if pos == nil then
        return nil
    end
    local validator = self.engine.point_valid
    if type(validator) ~= "function" then
        return nil
    end

    local span = (2 * math.pi) / attempts
    for attempt = 1, attempts do
        if not self.rate:TryQuery(M.OWNER, now) then
            self.stats.refused_queries = self.stats.refused_queries + 1
            return nil
        end
        local angle = (attempt - 1) * span + self.rng() * span
        local dist = rmin + (rmax - rmin) * self.rng()
        local x = pos.x + math.cos(wrap_angle(angle)) * dist
        local z = pos.z + math.sin(wrap_angle(angle)) * dist
        local ok, legal
        ok, legal = pcall(validator, x, z, attempt)
        if ok and legal == true then
            return { x = x, z = z, attempt = attempt, r = dist }
        end
    end
    return nil
end

--- Realise one plan entry. Every spawn consumes a real spawn token; the
-- werebeast adapter uses the OFFICIAL component and no drops are left behind.
function Runtime:spawn_unit(prefab, point, owner, entry)
    local now = self.now()
    if not self.rate:TrySpawn(owner or M.OWNER, 1, now) then
        self.stats.refused_spawns = self.stats.refused_spawns + 1
        return nil
    end
    if events.is_forbidden(prefab) or events.is_nonspawnable(prefab) then
        return nil
    end
    local inst = self:call("spawn_prefab", prefab)
    if inst == nil then
        return nil
    end
    if point ~= nil then
        self:call("place", inst, point.x, point.z)
    end

    if entry ~= nil and entry.mode == events.SPAWN_MODE_WEREBEAST then
        local wb = inst.components and inst.components.werebeast or nil
        if wb == nil or type(wb.SetWere) ~= "function" then
            -- never fake a werepig: remove and fail the spawn cleanly
            self:call("remove", inst)
            return nil
        end
        local ok = pcall(wb.SetWere, wb, M.WERE_SECONDS)
        if not ok then
            self:call("remove", inst)
            return nil
        end
    end

    if self:call("set_brain", inst) ~= true then
        self:call("remove", inst)
        return nil
    end
    M.clear_loot(inst)
    return inst
end

function Runtime:mark_owned(inst, owner, flags)
    if inst == nil then
        return false
    end
    inst.persists = false
    if type(inst.AddTag) == "function" then
        inst:AddTag("ascension_event_owned")
    end
    if flags ~= nil and flags.marker ~= nil then
        inst.ascension_event_marker = tostring(flags.marker)
    end
    if flags ~= nil and flags.event_id ~= nil then
        inst.ascension_event_id = tostring(flags.event_id)
    end
    -- Suppress any attached ordinary-growth contribution (tag alone detaches it
    -- on the next manager pass; ask the manager directly when available).
    self:call("suppress_growth", inst)
    self:call("on_combat", inst, function(player, attacked)
        if
            player ~= nil
            and player.userid ~= nil
            and player.HasTag ~= nil
            and player:HasTag("player")
            and not player:HasTag("playerghost")
        then
            if attacked then
                self:note_combat(tostring(player.userid), self.now())
            else
                self.executor:note_combat(nil, self.now())
            end
        end
    end)
    self:attach_cleanup(inst, flags)
    return true
end

function Runtime:attach_cleanup(inst, flags)
    if inst == nil then
        return
    end
    local marker = flags and flags.marker
    if marker == nil then
        return
    end
    self:call("on_remove", inst, function()
        if self.executor ~= nil then
            self.executor:entity_removed(tostring(marker))
        end
    end)
end

function Runtime:executor_deps()
    local self_ = self
    return {
        now = function()
            return self_.now()
        end,
        announce = function(info)
            self_:announce(info)
        end,
        find_point = function(target, rmin, rmax, attempts)
            return self_:find_point(target, rmin, rmax, attempts)
        end,
        spawn = function(prefab, point, owner, entry)
            return self_:spawn_unit(prefab, point, owner, entry)
        end,
        remove = function(entity)
            self_:call("remove", entity)
        end,
        budget = self.budget,
        mark_owned = function(entity, owner, flags)
            self_:mark_owned(entity, owner, flags)
        end,
        owner = M.OWNER,
    }
end

--------------------------------------------------------------------------
-- announcements (bilingual, verified context only)
--------------------------------------------------------------------------

function Runtime:announce(info)
    if type(info) ~= "table" then
        return
    end
    local lang = self.language
    local msg
    if info.kind == "warning" then
        local n = (self.warned[info.event_id] or 0)
        if n >= 2 then
            return
        end -- bounded: one warning per event (+1 re-warn)
        self.warned[info.event_id] = n + 1
        msg = localization.event_warning(lang, info.event_type, info.seconds)
    elseif info.kind == "start" then
        msg = localization.event_start(lang, info.event_type)
    elseif info.kind == "end" then
        msg = localization.event_cancel(lang, info.event_type, info.reason or "done")
    else
        return
    end
    self:call("announce", info.kind, msg, info)
end

--- A per-player join summary (used by the world's JoinSummary). Prefers the
-- player's own talker, then a single-player local notice - never a global spam.
function Runtime:join_summary(player, stage, day)
    local lang = self.language
    local msg = localization.join_summary(lang, stage or 1, day or 1)
    local said = self:call("talk", player, msg)
    if said == nil then
        self:call("announce_local", msg)
    end
    return msg
end

--- A newcomer opts in ONLY by attacking one of OUR event units. Registering the
-- opt-in adds no waves; it only refreshes the combat timer.
function Runtime:note_combat(player_id, now)
    if self.executor.state ~= "warning" and self.executor.state ~= "active" then
        return false
    end
    if player_id ~= nil then
        self.opt_in[tostring(player_id)] = true
    end
    if self.executor ~= nil and self.executor.note_combat ~= nil then
        return self.executor:note_combat(player_id, now or self.now())
    end
    return false
end

--- Whether the event brain may treat `player_id` as a target: an opted-in
--- attacker or an eligible (age-qualified, non-ghost) player. Never a neutral,
--- tame, follower or a player outside the eligibility rules.
function Runtime:is_target_allowed(player_id)
    if player_id == nil then
        return false
    end
    player_id = tostring(player_id)
    for _, p in ipairs(self:eligible_players(nil)) do
        if p.id == player_id then
            return not p.ghost and (p.age_days >= events.MIN_AGE_DAYS or self.opt_in[player_id] == true)
        end
    end
    return false
end

--------------------------------------------------------------------------
-- handshake (bounded 1,2,5,10s retry until known and connected)
--------------------------------------------------------------------------

function Runtime:update_handshake(now, ctx)
    if self.is_master then
        self.handshake.known = true
        return
    end
    local known = ctx and ctx.canonical_known
    if known == nil then
        known = self.handshake.known
    end
    known = known and self:peer_ok(self.master_id)
    if known then
        self.handshake.known = true
        self.handshake.attempts = 0
        self.handshake.next_at = nil
        return
    end
    self.handshake.known = false
    if self.handshake.next_at == nil or now >= self.handshake.next_at then
        if type(self.request_summary) == "function" then
            pcall(self.request_summary)
        end
        local i = self.handshake.attempts + 1
        self.handshake.attempts = i
        local idx = i
        local n = #M.HANDSHAKE_RETRY
        if idx > n then
            idx = n
        end
        self.handshake.next_at = now + M.HANDSHAKE_RETRY[idx]
    end
end

--- Called by the world when a canonical master summary was actually applied.
function Runtime:on_summary_applied()
    self.handshake.known = true
    self.handshake.attempts = 0
    self.handshake.next_at = nil
end

function Runtime:peer_ok(shardid)
    if type(self.peer_available) == "function" then
        local ok, res = pcall(self.peer_available, shardid)
        if ok and res ~= nil then
            return res == true
        end
    end
    if self.net ~= nil then
        local res = self.net:peer_available(shardid)
        if res ~= nil then
            return res == true
        end
    end
    return tostring(shardid) == self.shard_id -- remote unknown fails closed
end

--------------------------------------------------------------------------
-- routing / protocol
--------------------------------------------------------------------------

--- Validate an incoming start action. Returns (true) or (false, reason).
function Runtime:validate_action(action)
    if type(action) ~= "table" then
        return false, "malformed"
    end
    local id = action.event_id
    if id == nil or type(id) ~= "string" or id == "" then
        return false, "no-id"
    end
    local et = action.event_type
    if et ~= events.EVENT_INVASION and et ~= events.EVENT_FULLMOON then
        return false, "event-type"
    end
    local safe = events.assert_plan_safe(et)
    if not safe then
        return false, "unsafe-plan"
    end
    if action.target == nil then
        return false, "no-target"
    end
    return true
end

--- Route an emitted start action: local execution without an RPC to self, or a
-- real primitives-only packet to the assigned shard.
function Runtime:route(action)
    local shard = tostring(action.shard or self.shard_id)
    if shard == tostring(self.shard_id) then
        local ok = self:local_prepare(action, false)
        if ok and self.is_master then
            self.coordinator:ack(action.event_id, self.shard_id, true)
            self.coordinator:start(action.event_id)
        end
        return ok
    end
    if self.net == nil or not self.net:send_ready() then
        return false, "no-net"
    end
    if not self:peer_ok(shard) then
        self.peer_down = true
        return false, "peer-down"
    end
    return self.net:broadcast(
        shard,
        "event",
        M.PROTOCOL_VERSION,
        action.event_id,
        action.event_type,
        shard,
        action.target,
        action.day or 0,
        action.warning or events.WARNING_SECONDS
    )
end

--- Execute a validated action locally. When `remote` is true the acceptance is
-- reported back to the canonical master with an ack packet.
function Runtime:local_prepare(action, remote)
    -- A shard whose canonical state is still UNKNOWN must not start a wave; the
    -- master retries once a real summary (or a fresh heartbeat) lands.
    if not self.is_master and not self.handshake.known then
        if remote and self.net ~= nil then
            self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id or "", 0, "unknown-state")
        end
        return false, "unknown-state"
    end
    local ok, why = self:validate_action(action)
    if not ok then
        self.stats.refused_events = self.stats.refused_events + 1
        if remote and self.net ~= nil then
            self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id or "", 0, why or "refused")
        end
        return false, why
    end
    -- A remote prepare reserves a token ONLY. Warning and waves begin after
    -- a matching canonical commit; an orphaned/late prepare is harmless.
    if remote then
        if tostring(action.shard) ~= self.shard_id then
            return false, "wrong-shard"
        end
        local seq = tonumber(action.event_id:match("^asc%-evt%-%d+%-(%d+)$"))
        if seq == nil then
            return false, "malformed-token"
        end
        local same = self.prepared and self.prepared.event_id == action.event_id
        local running = self.executor.event_id == action.event_id and self.executor.state ~= "idle"
        if not same and not running then
            if seq <= self.token_highwater then
                return false, "replay"
            end
            if self.executor.state ~= "idle" or self.pending_done ~= nil then
                return false, "busy"
            end
            self.token_highwater = seq
            self.prepared = action
        end
        if self.net ~= nil then
            self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id, 1, "accept")
        end
        return true
    end
    local started, why = self.executor:start(action)
    if started then
        if remote and self.net ~= nil then
            self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id, 1, "accept")
        end
        return true
    end
    if why == "duplicate" then
        -- Idempotent re-delivery of an action this shard already accepted: ack
        -- positive again instead of bouncing the master into a retry storm.
        if remote and self.net ~= nil then
            self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id, 1, "accept")
        end
        return true
    end
    if remote and self.net ~= nil then
        self.net:broadcast(self.master_id, "ack", M.PROTOCOL_VERSION, action.event_id, 0, why or "busy")
    end
    return false, why or "busy"
end

--- Packet dispatcher (called by the net adapter).
function Runtime:on_packet(channel, shardid, ...)
    if channel == "event" then
        return self:on_event_packet(shardid, ...)
    end
    if channel == "ack" then
        return self:on_ack_packet(shardid, ...)
    end
    if channel == "commit" then
        return self:on_commit_packet(shardid, ...)
    end
    if channel == "cancel" then
        return self:on_cancel_packet(shardid, ...)
    end
    if channel == "done" then
        return self:on_done_packet(shardid, ...)
    end
    if channel == "settled" then
        return self:on_settled_packet(shardid, ...)
    end
    if channel == "heartbeat" then
        return self:on_heartbeat_packet(shardid, ...)
    end
    self.stats.refused_packets = self.stats.refused_packets + 1
    self:diag("unknown channel " .. tostring(channel))
    return false, "unknown-channel"
end

function Runtime:on_event_packet(shardid, version, event_id, event_type, shard, target, day, warning)
    -- ACTIONS must come from the canonical master shard.
    if tostring(shardid) ~= tostring(self.master_id) then
        self.stats.refused_packets = self.stats.refused_packets + 1
        self:diag("event packet from non-canonical sender " .. tostring(shardid))
        return false, "not-canonical"
    end
    if version ~= M.PROTOCOL_VERSION then
        self.stats.refused_packets = self.stats.refused_packets + 1
        self:diag("event packet version mismatch")
        return false, "version"
    end
    local action = {
        kind = "start",
        event_id = event_id,
        event_type = event_type,
        shard = shard,
        target = target,
        day = day,
        warning = warning,
    }
    return self:local_prepare(action, true)
end

function Runtime:on_ack_packet(shardid, version, event_id, accepted, reason)
    if not self.is_master then
        return false, "not-master"
    end
    if shardid == nil then
        self.stats.refused_packets = self.stats.refused_packets + 1
        self:diag("ack with nil sender refused")
        return false, "no-shard"
    end
    if version ~= M.PROTOCOL_VERSION then
        self.stats.refused_packets = self.stats.refused_packets + 1
        return false, "version"
    end
    local ok, why = self.coordinator:ack(event_id, shardid, (accepted == 1 or accepted == true))
    if ok then
        self.coordinator:start(event_id)
        self:send_commit()
    else
        self.stats.refused_packets = self.stats.refused_packets + 1
        self:diag("ack refused: " .. tostring(why))
    end
    return ok, why
end

function Runtime:send_commit()
    local c = self.coordinator
    if not self.is_master or c.state ~= "running" or c.event_id == nil then
        return false
    end
    if tostring(c.shard) == self.shard_id then
        return true
    end
    self.protocol_next = self.now() + 5
    if self.net == nil or not self:peer_ok(c.shard) then
        return false
    end
    return self.net:broadcast(c.shard, "commit", M.PROTOCOL_VERSION, c.event_id)
end

function Runtime:on_commit_packet(shardid, version, event_id)
    if tostring(shardid) ~= self.master_id then
        return false, "not-canonical"
    end
    if version ~= M.PROTOCOL_VERSION then
        return false, "version"
    end
    if self.is_master then
        return false, "not-secondary"
    end
    if not self.handshake.known then
        return false, "unknown-state"
    end
    if event_id == self.executor.event_id and self.executor.state ~= "idle" then
        return true, "duplicate"
    end
    if self.prepared == nil or self.prepared.event_id ~= event_id then
        return false, "no-prepare"
    end
    local action = self.prepared
    self.prepared = nil
    return self.executor:start(action)
end

function Runtime:on_cancel_packet(shardid, version, event_id, reason)
    if tostring(shardid) ~= tostring(self.master_id) then
        return false, "not-canonical"
    end
    if version ~= M.PROTOCOL_VERSION then
        return false, "version"
    end
    if type(event_id) ~= "string" or event_id == "" then
        return false, "no-id"
    end
    local seq = tonumber(event_id:match("^asc%-evt%-%d+%-(%d+)$"))
    if seq == nil then
        return false, "malformed-token"
    end
    self.token_highwater = math.max(self.token_highwater, seq)
    if self.prepared and self.prepared.event_id == event_id then
        self.prepared = nil
    end
    if event_id == self.executor.event_id then
        self.executor:cancel(reason or "remote-cancel")
    end
    -- A matching cancellation is acknowledged even after the owner restarted
    -- (its units do not persist); the master otherwise keeps the slot forever.
    self.pending_done = { id = event_id, reason = reason or "remote-cancel" }
    self.protocol_next = nil
    self:reconcile_finish()
    return true
end

function Runtime:on_done_packet(shardid, version, event_id, reason)
    if not self.is_master then
        return false, "not-master"
    end
    local settled = self.last_settled
        and self.last_settled.id == event_id
        and self.last_settled.shard == tostring(shardid)
    if shardid == nil or (tostring(shardid) ~= tostring(self.coordinator.shard) and not settled) then
        self.stats.refused_packets = self.stats.refused_packets + 1
        return false, "wrong-shard"
    end
    if version ~= M.PROTOCOL_VERSION then
        return false, "version"
    end
    local c = self.coordinator
    local ok, why = c:finish(event_id, reason or "done")
    if ok then
        self.last_settled = { id = event_id, shard = tostring(shardid) }
        self.cancel_on_resume = false
    end
    local duplicate = self.last_settled
        and self.last_settled.id == event_id
        and self.last_settled.shard == tostring(shardid)
    if (ok or duplicate) and self.net ~= nil then
        self.net:broadcast(shardid, "settled", M.PROTOCOL_VERSION, event_id)
    end
    return ok or duplicate, why
end

function Runtime:on_settled_packet(shardid, version, event_id)
    if tostring(shardid) ~= self.master_id then
        return false, "not-canonical"
    end
    if version ~= M.PROTOCOL_VERSION then
        return false, "version"
    end
    if self.pending_done == nil or self.pending_done.id ~= event_id then
        return false, "mismatch"
    end
    if self.executor.event_id == event_id then
        self.executor:reset()
    end
    self.pending_done, self.prepared, self.protocol_next = nil, nil, nil
    return true
end

--- Encode + send this shard's eligible players to the canonical master. Bounded
-- player count; every field is a primitive. Sent at most once per interval.
function Runtime:send_heartbeat(now)
    if self.is_master then
        return false, "is-master"
    end
    if self.net == nil or not self.net:send_ready() then
        return false, "no-net"
    end
    now = now or self.now()
    if self.heartbeat_next ~= nil and now < self.heartbeat_next then
        return false, "wait"
    end
    self.heartbeat_next = now + M.HEARTBEAT_INTERVAL
    local players = self:eligible_players(nil)
    local args = { M.PROTOCOL_VERSION, #players }
    for _, p in ipairs(players) do
        args[#args + 1] = p.id
        args[#args + 1] = p.age_days
        args[#args + 1] = p.ghost and 1 or 0
        args[#args + 1] = p.shard
    end
    return self.net:broadcast(self.master_id, "heartbeat", unpack(args))
end

--- Master-side heartbeat ingest. A bounded, validated decode; the sender must be
-- a NON-NIL remote shard. Older heartbeats are replaced monotonically by time.
function Runtime:on_heartbeat_packet(shardid, version, count, ...)
    if not self.is_master then
        return false, "not-master"
    end
    if shardid == nil then
        return false, "no-shard"
    end
    if tostring(shardid) == tostring(self.shard_id) then
        return false, "self"
    end
    if version ~= M.PROTOCOL_VERSION then
        self.stats.refused_packets = self.stats.refused_packets + 1
        return false, "version"
    end
    local n = tonumber(count)
    if n == nil or n < 0 then
        return false, "malformed"
    end
    if n > M.MAX_PLAYERS then
        n = M.MAX_PLAYERS
    end
    local args = { ... }
    local players = {}
    for i = 1, n do
        local base = (i - 1) * 4
        local id = args[base + 1]
        if type(id) ~= "string" then
            break
        end
        players[#players + 1] = {
            id = id,
            age_days = tonumber(args[base + 2]) or 0,
            ghost = (args[base + 3] == 1 or args[base + 3] == true),
            shard = tostring(args[base + 4] or shardid),
        }
    end
    self.remote[tostring(shardid)] = { at = self.now(), players = players }
    return true
end

--- Fresh remote players only. A stale heartbeat (peer silent/lost) removes that
-- shard's players from eligibility instead of guessing.
function Runtime:remote_players(now)
    now = now or self.now()
    local out = {}
    for shardid, entry in pairs(self.remote) do
        if self:peer_ok(shardid) and (now - (entry.at or 0)) <= M.HEARTBEAT_STALE then
            for _, p in ipairs(entry.players or {}) do
                out[#out + 1] = p
            end
        end
    end
    return out
end

--- Release the coordinator slot when the local executor has reached a terminal
-- state, and (on a cave) tell the master the event is done.
function Runtime:reconcile_finish()
    local ex = self.executor
    if ex.state == "done" or ex.state == "cancelled" then
        if ex.event_id ~= nil then
            self.last_finished = { id = ex.event_id, reason = ex.end_reason or "done" }
            self.pending_done = self.pending_done or self.last_finished
            self.opt_in = {}
            self.warned = {}
        end
    end
    local done = self.pending_done
    if done == nil then
        return
    end
    if self.is_master then
        self.coordinator:finish(done.id, done.reason)
        ex:reset()
        self.pending_done = nil
    elseif
        self.net ~= nil
        and self.net:send_ready()
        and (self.protocol_next == nil or self.now() >= self.protocol_next)
    then
        self.protocol_next = self.now() + 5
        self.net:broadcast(self.master_id, "done", M.PROTOCOL_VERSION, done.id, done.reason)
    end
end

--------------------------------------------------------------------------
-- tick
--------------------------------------------------------------------------

function Runtime:eligible_players(ctx)
    local src = nil
    if ctx ~= nil and type(ctx.players) == "table" then
        src = ctx.players
    else
        src = self:call("get_players") or {}
    end
    local out = {}
    local function consider(p)
        if #out >= M.MAX_PLAYERS then
            return
        end
        if type(p) ~= "table" or p.id == nil then
            return
        end
        local age = tonumber(p.age_days) or 0
        local ghost = p.ghost == true or p.limbo == true or p.near_boss == true
        local shard = p.shard or self.shard_id
        if p.valid == false then
            return
        end
        out[#out + 1] = {
            id = tostring(p.id),
            age_days = age,
            ghost = ghost,
            shard = tostring(shard),
        }
    end
    for i = 1, #src do
        consider(src[i])
    end
    -- The master additionally folds in FRESH remote heartbeat players.
    if self.is_master then
        for _, p in ipairs(self:remote_players()) do
            consider(p)
        end
    end
    return out
end

function Runtime:coordinator_ctx(ctx, now)
    ctx = ctx or {}
    local known = (ctx.canonical_known ~= false) and self.handshake.known
    local cctx = {
        day = ctx.day,
        is_master = self.is_master,
        canonical_known = known and not self.peer_down,
        adoption_start_day = ctx.adoption_start_day,
        fullmoon = ctx.fullmoon == true,
        boss_nearby = ctx.boss_nearby == true,
        no_eligible = ctx.no_eligible == true,
        players = self:eligible_players(ctx),
    }
    return cctx
end

function Runtime:executor_ctx(ctx)
    ctx = ctx or {}
    local ready = true
    if not self.is_master then
        ready = self.handshake.known
    end
    if self.peer_down then
        ready = false
    end
    return {
        execution_ready = ready,
        target_valid = ctx.target_valid,
        any_player_valid = ctx.any_player_valid,
    }
end

function Runtime:tick(now, ctx)
    if not self.enabled then
        return
    end
    now = now or self.now()
    self:update_handshake(now, ctx)

    -- Re-assess peer connectivity; a recovered summary clears the pause.
    if self.peer_down then
        local shard = self.coordinator.shard
        if shard == nil or self:peer_ok(shard) then
            self.peer_down = false
        end
    end

    -- A cave advertises its eligible players to the master on a bounded cadence.
    if not self.is_master then
        self:send_heartbeat(now)
    end

    if self.is_master and self.cancel_on_resume and self.coordinator.event_id ~= nil then
        local c = self.coordinator
        if tostring(c.shard) == self.shard_id then
            self.executor:cancel("restart-cancel")
            c:finish(c.event_id, "restart-cancel")
            self.cancel_on_resume = false
        elseif self.protocol_next == nil or now >= self.protocol_next then
            self.protocol_next = now + 5
            if self.net and self:peer_ok(c.shard) then
                self.net:broadcast(c.shard, "cancel", M.PROTOCOL_VERSION, c.event_id, "restart-cancel")
            end
        end
    elseif self.is_master and (self.protocol_next == nil or now >= self.protocol_next) then
        self:send_commit()
    end
    self.coordinator:update(now, self:coordinator_ctx(ctx, now))
    self.executor:update(now, self:executor_ctx(ctx))
    self:reconcile_finish()
end

--------------------------------------------------------------------------
-- persistence (v2 durable facts; no raw userdata / GUIDs)
--------------------------------------------------------------------------

function Runtime:serialize()
    return {
        version = M.PROTOCOL_VERSION,
        enabled = self.enabled,
        handshake_known = self.handshake.known,
        coordinator = self.coordinator:serialize(),
        executor = self.executor:serialize(),
        token_highwater = self.token_highwater,
        pending_done = self.pending_done,
        last_settled = self.last_settled,
        prepared_id = self.prepared and self.prepared.event_id or nil,
    }
end

--- Restore durable facts. Returns (true) or (false, reason). The executor
--- restores relative clocks; a cave resumes UNKNOWN until a real summary lands.
function Runtime:deserialize(data)
    if type(data) ~= "table" then
        return false, "no-data"
    end
    if data.version ~= M.PROTOCOL_VERSION and data.version ~= 1 then
        return false, "version"
    end
    if type(data.coordinator) == "table" then
        self.coordinator:deserialize(data.coordinator)
    end
    if type(data.executor) == "table" then
        self.executor:deserialize(data.executor)
    end
    self.token_highwater = math.max(0, tonumber(data.token_highwater) or 0)
    self.last_settled = data.last_settled
    self.pending_done = data.pending_done
    self.prepared = nil
    -- Event units deliberately do not persist. Restore scheduling and spent
    -- tokens; retire the interrupted encounter instead of replaying waves.
    local interrupted = self.executor.event_id or data.prepared_id
    if interrupted ~= nil then
        self.executor:cancel("restart-cancel")
        self.pending_done = { id = interrupted, reason = "restart-cancel" }
    end
    self.cancel_on_resume = self.is_master and self.coordinator.event_id ~= nil
    if self.is_master then
        self.handshake.known = true
    else
        -- A cave deliberately resumes UNKNOWN and re-acquires the canonical
        -- state through a real summary, never from a persisted guess.
        self.handshake.known = false
    end
    self.handshake.attempts = 0
    self.handshake.next_at = nil
    return true
end

--- Remove ONLY event-owned units and release our budget owner. Idempotent.
function Runtime:cleanup()
    if self.executor ~= nil and self.executor.owned_count ~= nil then
        self.executor:cancel("world-remove")
    end
    if self.budget ~= nil then
        self.budget:release_owner(M.OWNER)
    end
end

M.Runtime = Runtime

return M
