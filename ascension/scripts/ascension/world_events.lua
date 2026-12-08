-- Ascension pure-Lua module: optional invasion / full-moon events.
-- Lua 5.1 compatible. No engine dependency. No globals written.
--
-- Two cooperating objects, both fully testable without a game:
--
--   Coordinator — the CANONICAL (master) decision machine. It owns the single
--     global event slot, the day-based eligibility/cooldown rules and the
--     unique persisted event id, and it emits plain `start` ACTION tables to an
--     injected routing function. It never assumes the local server is master.
--
--   Executor — the LOCAL runtime that a shard builds after it receives a
--     matching action (or restores one from a save). It drives the wave
--     lifecycle through injected callbacks (now / announce / find_point /
--     spawn / remove / budget), so the real finite-state machine can be tested
--     without DST.
--
-- Honesty: this file is pure logic. It does not spawn anything in-engine, does

-- integration calls required to wire it into the existing world component and

--
-- Official-prefab discipline (review fix 1):
--   `werepig` is NOT an official spawn prefab. Build 756039 registers `pigman`
--   (scripts/prefabs/pigman.lua) and the were-form is produced by the official
--   `werebeast` component: `inst.components.werebeast:SetWere(...)` (see
--   scripts/components/werebeast.lua). The full-moon plan therefore spawns a
--   real `pigman` and carries an explicit `mode = "werebeast"` descriptor. No
--   `SpawnPrefab("werepig")` is ever requested. A spawn adapter is exported so
--   the future engine layer can translate the descriptor into the native calls.

local C = require("ascension.constants")
local catalog = require("ascension.catalog")

local M = {}

--------------------------------------------------------------------------
-- Event identity + capacity constants
--------------------------------------------------------------------------

M.EVENT_INVASION = "invasion"
M.EVENT_FULLMOON = "fullmoon"

-- Coordinator (day-based scheduling)
M.FIRST_ELIGIBLE_DAY = 35 -- no invasion before the world has matured
M.COOLDOWN_DAYS = 10 -- >= 10 world days between events
M.ONBOARDING_DAYS = 5 -- first-enable adaptation window blocks events
M.MIN_AGE_DAYS = 7 -- younger players are exempt and never targeted
M.WARNING_SECONDS = 30 -- guaranteed prewarning floor (seconds)

-- Pending (un-acked) start actions are retried with the SAME id, but only a
-- bounded number of times / for a bounded window. A start that is never
-- acknowledged is dropped; the coordinator never silently re-targets another
-- shard (which could produce a duplicate wave).
M.PENDING_MAX_RETRIES = 5
M.PENDING_TIMEOUT = 120 -- seconds a pending event may stay un-acked
-- A bounded retry CADENCE (seconds). An un-acked start is re-routed at most
-- once per interval, so the shard RPC is never driven every single frame while
-- the pending window is open.
M.PENDING_RETRY_INTERVAL = 1

-- Bounded "already finished" token history so a delayed duplicate action can
-- never replay an id that has already completed.
M.COMPLETED_HISTORY = 8

-- Executor (runtime capacity + lifecycle)
M.MAX_WAVES = 2
M.INVASION_TOTAL = 8 -- ordinary mobs across the whole event
M.FULLMOON_TOTAL = 3 -- transforms across the whole event
M.SPAWN_RMIN = 20
M.SPAWN_RMAX = 30
M.SPAWN_ATTEMPTS = 12 -- bounded find_point attempts (no endless retry)
M.WAVE_DELAY = 5 -- seconds between waves
M.EVENT_LIFETIME = 480 -- hard 8-minute runtime cap
M.CLEANUP_IDLE = 120 -- no valid combat for this long -> clean up

-- Executor persistence version. Version 1 is the legacy on-disk shape (absolute
-- GetTime facts, no phase/durations); version 2 stores RELATIVE durations and
-- the phase so a restart can never skip a pending warning nor duplicate waves.
M.EVENT_SAVE_VERSION = 2
M.EVENT_SAVE_VERSION_LEGACY = 1

-- Official spawn prefab for the were-form. `werepig` is a tag/build, not a
-- spawnable prefab; the transform is a component call on an official `pigman`.
M.PIGMAN_PREFAB = "pigman"
M.SPAWN_MODE_WEREBEAST = "werebeast"

-- Ordinary mobs only: no fire/ice variants, no boss bodies.
M.INVASION_PREFABS = { "hound", "spider", "bat" }

-- Prefab names that must never be requested from a spawner even though they are
-- not "forbidden drops": the were-form is a transformed pigman, never a spawn.
M.NON_SPAWNABLE_PREFABS = { werepig = true, wereplayer = true }

-- Forbidden spawns: elemental (fire/ice) units and every catalog boss body.
M.FORBIDDEN_PREFABS = { firehound = true, icehound = true }
for _, b in ipairs(catalog.BOSSES) do
    M.FORBIDDEN_PREFABS[b.prefab] = true
end

function M.is_forbidden(prefab)
    return M.FORBIDDEN_PREFABS[prefab] == true
end

function M.is_nonspawnable(prefab)
    return M.NON_SPAWNABLE_PREFABS[prefab] == true
end

--- Spawn adapters: how the engine layer must realise a plan descriptor. These
-- are DATA, not calls; this module never touches SpawnPrefab.
M.SPAWN_ADAPTERS = {
    [M.SPAWN_MODE_WEREBEAST] = {
        mode = M.SPAWN_MODE_WEREBEAST,
        prefab = M.PIGMAN_PREFAB,
        native = "components.werebeast:SetWere",
        steps = {
            "SpawnPrefab('" .. M.PIGMAN_PREFAB .. "')",
            "inst.components.werebeast:SetWere(were_time)",
        },
        note = "'werepig' is NOT an official spawn prefab; spawn 'pigman' and call "
            .. "the official werebeast component (scripts/components/werebeast.lua).",
    },
}

local function make_entry(prefab, mode, label)
    return { prefab = prefab, mode = mode, label = label or prefab }
end

local function cycle_count(list, count)
    local out = {}
    for i = 1, count do
        out[i] = make_entry(list[((i - 1) % #list) + 1])
    end
    return out
end

--- Finite spawn plan: an array of waves, each an array of DESCRIPTOR entries.
-- entry = { prefab = <official spawnable prefab>, mode = <adapter name|nil>,
--           label = <display name> }
-- The full-moon plan uses the official `pigman` prefab plus the explicit
-- `werebeast` mode; it keeps the safe total of 3.
function M.wave_plan(event_type)
    if event_type == M.EVENT_FULLMOON then
        local function were()
            return make_entry(M.PIGMAN_PREFAB, M.SPAWN_MODE_WEREBEAST, "werepig")
        end
        return { { were(), were() }, { were() } }
    end
    return {
        cycle_count(M.INVASION_PREFABS, 4),
        cycle_count(M.INVASION_PREFABS, 4),
    }
end

--- Flat list of the official spawn prefabs a plan will request, in order.
function M.plan_prefabs(event_type)
    local out = {}
    for _, wave in ipairs(M.wave_plan(event_type)) do
        for _, entry in ipairs(wave) do
            out[#out + 1] = entry.prefab
        end
    end
    return out
end

--- Total entities a plan may spawn (upper bound).
function M.plan_total(event_type)
    local total = 0
    for _, wave in ipairs(M.wave_plan(event_type)) do
        total = total + #wave
    end
    return total
end

--- Assert a plan contains no forbidden unit and no non-spawnable name.
-- Returns (ok, offender).
function M.assert_plan_safe(event_type)
    for _, wave in ipairs(M.wave_plan(event_type)) do
        for _, entry in ipairs(wave) do
            local p = entry.prefab
            if M.is_forbidden(p) or M.is_nonspawnable(p) then
                return false, p
            end
        end
    end
    return true
end

function M.official_prefab_set()
    return rawget(_G, "OFFICIAL_PREFABS")
end

--- Whether an official registry is available to cross-check against.
function M.official_registry_available()
    if rawget(_G, "OFFICIAL_PREFABS_AVAILABLE") == false then
        return false
    end
    return rawget(_G, "OFFICIAL_PREFABS") ~= nil
end

--- Does `name` exist in the injected official registry?
-- Returns true / false, or nil when the registry is missing (unknown universe).
function M.official_prefab_exists(name)
    local set = rawget(_G, "OFFICIAL_PREFABS")
    if set == nil then
        return nil
    end
    return set[name] == true
end

M.PLAN_STATUS_OK = "ok"
M.PLAN_STATUS_INCOMPLETE = "incomplete"
M.PLAN_STATUS_FAIL = "fail"

--- Validate every spawn prefab in a plan against the official registry.
-- Returns (ok, missing, status):
--   status "ok"         -> all prefabs verified official
--   status "incomplete" -> no registry available; NOT a silent pass
--   status "fail"       -> at least one prefab is missing / non-spawnable
-- `exists_fn` overrides the registry lookup for callers that already hold one.
function M.validate_plan(event_type, exists_fn)
    local exists
    if exists_fn ~= nil then
        exists = exists_fn
    elseif M.official_registry_available() then
        exists = M.official_prefab_exists
    else
        return false, {}, M.PLAN_STATUS_INCOMPLETE
    end
    local missing = {}
    for _, wave in ipairs(M.wave_plan(event_type)) do
        for _, entry in ipairs(wave) do
            local p = entry.prefab
            if M.is_nonspawnable(p) or exists(p) ~= true then
                missing[#missing + 1] = p
            end
        end
    end
    if #missing > 0 then
        return false, missing, M.PLAN_STATUS_FAIL
    end
    return true, missing, M.PLAN_STATUS_OK
end

--- Adapter descriptor for a plan entry, or nil for plain spawns.
function M.adapter_for(entry)
    if type(entry) ~= "table" or entry.mode == nil then
        return nil
    end
    return M.SPAWN_ADAPTERS[entry.mode]
end

--- Native steps the engine layer must run to realise an entry. Empty for a
-- plain spawn.
function M.adapter_steps(entry)
    local adapter = M.adapter_for(entry)
    return adapter ~= nil and adapter.steps or {}
end

--------------------------------------------------------------------------
-- Coordinator
--------------------------------------------------------------------------

M.Coordinator = {}

--- Build the canonical coordinator.
-- opts = {
--   invasion_enabled = bool,      -- default false
--   fullmoon_enabled = bool,      -- default false (independent)
--   onboarding_days, first_eligible_day, cooldown_days, warning_seconds,
--   pending_max_retries, pending_timeout,
--   onboarding_start_day = number|nil,
--   now = function() return seconds end,
--   route = function(action) ... end,   -- injected shard routing / broadcast
-- }
function M.new_coordinator(opts)
    opts = opts or {}
    local self = setmetatable({}, { __index = M.Coordinator })
    self.invasion_enabled = opts.invasion_enabled == true
    self.fullmoon_enabled = opts.fullmoon_enabled == true
    self.onboarding_days = opts.onboarding_days or M.ONBOARDING_DAYS
    self.first_eligible_day = opts.first_eligible_day or M.FIRST_ELIGIBLE_DAY
    self.cooldown_days = opts.cooldown_days or M.COOLDOWN_DAYS
    self.warning_seconds = math.max(opts.warning_seconds or M.WARNING_SECONDS, M.WARNING_SECONDS)
    self.pending_max_retries = opts.pending_max_retries or M.PENDING_MAX_RETRIES
    self.pending_timeout = opts.pending_timeout or M.PENDING_TIMEOUT
    self.pending_retry_interval = opts.pending_retry_interval or M.PENDING_RETRY_INTERVAL
    self.route = opts.route
    self.now = opts.now or function()
        return 0
    end
    self.onboarding_start_day = opts.onboarding_start_day

    self.seq = 0
    self.last_event_day = nil
    self.state = "idle" -- idle | pending | running
    self.event_id = nil
    self.event_type = nil
    self.shard = nil
    self.target = nil
    self.day = nil
    self.acked = false
    self.started = false
    self.skipped = nil
    self.pending_since = nil
    self.pending_retries = 0
    self.last_route_at = nil -- when the start action was last routed
    self.acked_at = nil -- when the assigned shard accepted
    self.completed = {} -- bounded ids that already finished
    self.tombstones = {} -- ids that must never be re-issued on this shard
    self.tombstone_order = {}
    self.completed_seq = 0
    return self
end

--- Player age is expressed in WORLD DAYS by the caller. The integration layer
-- converts the engine Age (seconds) to days BEFORE calling update(); this
-- module never converts seconds and never changes the 7-day floor.
local function valid_players(ctx)
    local out = {}
    local players = (ctx and ctx.players) or {}
    for i = 1, #players do
        local p = players[i]
        local age = tonumber(p.age_days) or 0
        if age >= M.MIN_AGE_DAYS and not p.ghost and p.id ~= nil then
            out[#out + 1] = p
        end
    end
    return out
end

--- Deterministic shard + target choice (smallest shard id, then smallest pid).
local function pick_shard_target(players)
    local shard = nil
    for _, p in ipairs(players) do
        local s = tostring(p.shard or "1")
        if shard == nil or s < shard then
            shard = s
        end
    end
    if shard == nil then
        return nil, nil
    end
    local target = nil
    for _, p in ipairs(players) do
        if tostring(p.shard or "1") == shard then
            local id = tostring(p.id)
            if target == nil or id < target then
                target = id
            end
        end
    end
    return shard, target
end

function M.Coordinator.diag(self, reason)
    local d = {
        state = self.state,
        event_id = self.event_id,
        event_type = self.event_type,
        reason = reason,
        action = nil,
        skipped = self.skipped,
    }
    if self.last_event_day ~= nil then
        d.last_event_day = self.last_event_day
    end
    return d
end

local function make_action(self)
    return {
        kind = "start",
        event_id = self.event_id,
        event_type = self.event_type,
        shard = self.shard,
        target = self.target,
        day = self.day,
        warning = self.warning_seconds,
    }
end

local function emit(self, now)
    local action = make_action(self)
    self.last_route_at = now or self.now()
    if self.route ~= nil then
        self.route(action)
    end
    return action
end

--- Record an id as already completed (bounded ring).
function M.Coordinator.is_completed(self, event_id)
    if event_id == nil then
        return false
    end
    for _, id in ipairs(self.completed) do
        if id == event_id then
            return true
        end
    end
    return false
end

function M.Coordinator._complete(self, event_id)
    if event_id == nil or self:is_completed(event_id) then
        return
    end
    self.completed[#self.completed + 1] = event_id
    while #self.completed > M.COMPLETED_HISTORY do
        table.remove(self.completed, 1)
    end
end

--- Mark a token as permanently spent on this shard. Unlike `completed` (a small
-- ring), tombstones are a set the durable save carries so a very late action for
-- a dropped/cancelled id can never be re-issued as a fresh global slot.
function M.Coordinator.tombstone(self, event_id)
    if event_id == nil then
        return false
    end
    event_id = tostring(event_id)
    local seq = tonumber(event_id:match("^asc%-evt%-%d+%-(%d+)$"))
    if seq ~= nil then
        self.completed_seq = math.max(self.completed_seq, seq)
    end
    if not self.tombstones[event_id] then
        self.tombstone_order[#self.tombstone_order + 1] = event_id
        self.tombstones[event_id] = true
        while #self.tombstone_order > M.COMPLETED_HISTORY do
            self.tombstones[table.remove(self.tombstone_order, 1)] = nil
        end
    end
    return true
end

function M.Coordinator.is_tombstoned(self, event_id)
    if event_id == nil then
        return false
    end
    local seq = tonumber(tostring(event_id):match("^asc%-evt%-%d+%-(%d+)$"))
    if seq ~= nil and seq <= self.completed_seq then
        return true
    end
    return self.tombstones[tostring(event_id)] == true
end

--- Release the single global slot without treating it as a completed event.
local function clear_slot(self)
    self.event_id = nil
    self.event_type = nil
    self.shard = nil
    self.target = nil
    self.day = nil
    self.acked = false
    self.started = false
    self.pending_since = nil
    self.pending_retries = 0
    self.last_route_at = nil
    self.acked_at = nil
end

--- Advance the coordinator. `ctx` describes the canonical world view:
-- ctx = {
--   day = number, is_master = bool, canonical_known = bool,
--   adoption_start_day = number|nil, fullmoon = bool,
--   boss_nearby = bool, no_eligible = bool,     -- optional skip gates
--   players = { { id=, age_days=, ghost=, shard= } },
-- }
function M.Coordinator.update(self, now, ctx)
    now = now or self.now()
    ctx = ctx or {}
    self.skipped = nil

    -- A running event holds the single global slot until finish().
    if self.state == "running" then
        return self:diag("running")
    end

    -- A pending event is retried with the SAME id, but only a bounded number of
    -- times / for a bounded window. It never re-targets another shard.
    if self.state == "pending" then
        if ctx.is_master ~= true then
            return self:diag("not-master")
        end
        if ctx.canonical_known == false then
            return self:diag("unknown-state")
        end
        -- Once the assigned shard ACCEPTED the event, the global slot is HELD
        -- for the full warning/running lifecycle. It is never timed out, never
        -- retried and never freed to another world's event; only an explicit
        -- done/cancel (finish) releases it. This is the protocol fix: an
        -- `acked == true` pending must not be dropped, otherwise a late pending
        -- action could spawn a second global-slot event.
        if self.acked then
            return self:diag("acked")
        end
        local retry_due = self.last_route_at == nil or now - self.last_route_at >= self.pending_retry_interval
        if retry_due then
            self.pending_retries = self.pending_retries + 1
        end
        local age = now - (self.pending_since or now)
        if self.pending_retries > self.pending_max_retries or age > self.pending_timeout then
            -- Bounded: drop the un-acked event. Record it (ring + tombstone) so a
            -- very late action is recognised as a replay, and do NOT move to
            -- another shard.
            local dropped_type = self.event_type
            self:_complete(self.event_id)
            self:tombstone(self.event_id)
            clear_slot(self)
            self.state = "idle"
            self.skipped = { event_type = dropped_type, reason = "no-ack" }
            return self:diag("pending-timeout")
        end
        -- Bounded retry CADENCE: re-route at most once per interval rather than
        -- driving the shard RPC every update/frame.
        if self.last_route_at == nil or (now - self.last_route_at) >= self.pending_retry_interval then
            return self:diag_pending(now)
        end
        return self:diag("pending")
    end

    local day = tonumber(ctx.day)
    if day == nil then
        return self:diag("no-day")
    end

    -- Unknown canonical state pauses ALL new scheduling.
    if ctx.canonical_known == false then
        return self:diag("unknown-state")
    end
    -- Only the canonical master may create a wave; non-masters never schedule.
    if ctx.is_master ~= true then
        return self:diag("not-master")
    end

    -- Event-type choice: ordinary invasion takes the slot; an also-eligible full
    -- moon is SKIPPED on conflict (never queued as a follow-up). With both events
    -- disabled we report that before any window checks.
    local invasion_ok = self.invasion_enabled
    local fullmoon_ok = self.fullmoon_enabled and ctx.fullmoon == true
    local event_type = nil
    if invasion_ok then
        event_type = M.EVENT_INVASION
    elseif fullmoon_ok then
        event_type = M.EVENT_FULLMOON
    end
    if event_type == nil then
        return self:diag("disabled")
    end
    if invasion_ok and fullmoon_ok then
        self.skipped = { event_type = M.EVENT_FULLMOON, reason = "slot-conflict" }
    end

    -- Onboarding sits on top of the day gate; it never catches up missed waves.
    if self.onboarding_start_day == nil then
        self.onboarding_start_day = tonumber(ctx.adoption_start_day) or day
    end
    if day < self.onboarding_start_day + self.onboarding_days then
        return self:diag("onboarding")
    end

    if day < self.first_eligible_day then
        return self:diag("too-early")
    end

    if self.last_event_day ~= nil and day < self.last_event_day + self.cooldown_days then
        local d = self:diag("cooldown")
        d.cooldown_remaining_days = (self.last_event_day + self.cooldown_days) - day
        return d
    end

    -- Optional skip gates supplied by the caller BEFORE any event is created.
    if ctx.boss_nearby == true then
        return self:diag("boss-nearby")
    end
    if ctx.no_eligible == true then
        return self:diag("no-eligible-player")
    end

    local players = valid_players(ctx)
    if #players == 0 then
        return self:diag("no-eligible-player")
    end
    local shard, target = pick_shard_target(players)
    if shard == nil then
        return self:diag("no-eligible-player")
    end

    self.seq = self.seq + 1
    self.event_id = string.format("asc-evt-%d-%d", day, self.seq)
    self.event_type = event_type
    self.shard = shard
    self.target = target
    self.day = day
    self.acked = false
    self.started = false
    self.pending_since = now
    self.pending_retries = 0
    self.state = "pending"

    -- diag_pending performs the single routing emit for this scheduling pass.
    return self:diag_pending(now)
end

function M.Coordinator.diag_pending(self, now)
    local d = self:diag("pending")
    d.action = emit(self, now)
    if self.skipped ~= nil then
        d.skipped = self.skipped
    end
    return d
end

--- The shard acknowledges a start action. The ack MUST come from the shard the
-- event was assigned to (a NON-NIL sender): a foreign shard cannot hijack or
-- duplicate the event, and an anonymous/nil sender is refused outright.
-- A rejection (`accepted == false`) keeps the event un-acked so the next update
-- may retry the SAME id.
function M.Coordinator.ack(self, event_id, from_shard, accepted)
    if event_id == nil or event_id ~= self.event_id then
        return false, "mismatch"
    end
    if self:is_completed(event_id) or self:is_tombstoned(event_id) then
        return false, "replay"
    end
    if from_shard == nil then
        return false, "no-shard"
    end
    if tostring(from_shard) ~= tostring(self.shard) then
        return false, "wrong-shard"
    end
    if accepted == false then
        self.acked = false
        self.acked_at = nil
        return false, "rejected"
    end
    self.acked = true
    self.acked_at = self.now()
    return true
end

--- Mark the event as actually started (first wave). Requires the current
-- pending event and a matching non-nil id. Duplicate starts are no-ops.
function M.Coordinator.start(self, event_id)
    if event_id == nil then
        return false, "no-token"
    end
    if self:is_completed(event_id) or self:is_tombstoned(event_id) then
        return false, "replay"
    end
    if self.event_id == nil or event_id ~= self.event_id then
        return false, "mismatch"
    end
    if self.state ~= "pending" then
        return false, "not-pending"
    end
    if self.started then
        return false, "duplicate"
    end
    self.started = true
    self.state = "running"
    self.last_event_day = self.day
    return true
end

--- Release the slot. Cooldown is measured from the start day. A nil id is
-- refused so a stray `finish(nil)` can never release an unrelated event.
function M.Coordinator.finish(self, event_id, reason)
    if event_id == nil then
        return false, "no-token"
    end
    if self.event_id == nil or event_id ~= self.event_id then
        return false, "mismatch"
    end
    self:_complete(event_id)
    self:tombstone(event_id)
    clear_slot(self)
    self.state = "idle"
    self.skipped = nil
    return true, reason
end

local function sorted_string_keys(t)
    local out = {}
    for k in pairs(t or {}) do
        out[#out + 1] = tostring(k)
    end
    table.sort(out)
    return out
end

function M.Coordinator.serialize(self)
    local completed = {}
    for i, id in ipairs(self.completed) do
        completed[i] = id
    end
    return {
        version = C.SAVE_VERSION,
        state = self.state,
        seq = self.seq,
        last_event_day = self.last_event_day,
        onboarding_start_day = self.onboarding_start_day,
        event_id = self.event_id,
        event_type = self.event_type,
        shard = self.shard,
        target = self.target,
        day = self.day,
        acked = self.acked,
        started = self.started,
        pending_retries = self.pending_retries,
        completed = completed,
        tombstones = sorted_string_keys(self.tombstones),
        completed_seq = self.completed_seq,
    }
end

function M.Coordinator.deserialize(self, data)
    if type(data) ~= "table" then
        return false, "no-data"
    end
    if data.version ~= C.SAVE_VERSION then
        return false, "version"
    end
    self.seq = tonumber(data.seq) or 0
    self.last_event_day = tonumber(data.last_event_day) or nil
    self.onboarding_start_day = tonumber(data.onboarding_start_day) or nil
    self.event_id = data.event_id
    self.event_type = data.event_type
    self.shard = data.shard
    self.target = data.target
    self.day = tonumber(data.day) or nil
    self.acked = data.acked == true
    self.started = data.started == true
    self.pending_retries = tonumber(data.pending_retries) or 0
    self.completed = {}
    if type(data.completed) == "table" then
        for _, id in ipairs(data.completed) do
            if type(id) == "string" then
                self.completed[#self.completed + 1] = id
            end
        end
    end
    self.tombstones = {}
    self.tombstone_order = {}
    self.completed_seq = math.max(0, tonumber(data.completed_seq) or 0)
    if type(data.tombstones) == "table" then
        for _, id in ipairs(data.tombstones) do
            if type(id) == "string" then
                self:tombstone(id)
            end
        end
    end
    if data.state == "pending" or data.state == "running" then
        self.state = data.state
        self.pending_since = self.now()
    else
        self.state = "idle"
        self.pending_since = nil
    end
    -- A restored pending event re-routes on the next update (the routing clock
    -- is a process-local fact, never persisted).
    self.last_route_at = nil
    self.acked_at = self.acked and self.now() or nil
    return true
end

--------------------------------------------------------------------------
-- Executor
--------------------------------------------------------------------------

M.Executor = {}

--- Build the local executor.
-- opts = {
--   now = function() return seconds end,
--   announce = function(info) ... end,
--   find_point = function(target, rmin, rmax, attempts) return {x=,z=}|nil end,
--   spawn = function(prefab, point, owner, entry) return entity|nil end,
--   remove = function(entity) ... end,
--   budget = budgets instance (optional),   -- shared per-shard budget
--   mark_owned = function(entity, owner, flags) ... end (optional),
--   owner = string (default "ascension-event"),
-- }
function M.new_executor(opts)
    opts = opts or {}
    local self = setmetatable({}, { __index = M.Executor })
    self.now = opts.now or function()
        return 0
    end
    self.announce = opts.announce
    self.find_point = opts.find_point or function()
        return nil
    end
    self.spawn = opts.spawn or function()
        return nil
    end
    self.remove = opts.remove or function() end
    self.budget = opts.budget
    self.mark_owned = opts.mark_owned
    self.owner = opts.owner or "ascension-event"

    self.state = "idle" -- idle | warning | active | done | cancelled
    self.event_id = nil
    self.event_type = nil
    self.shard = nil
    self.target = nil
    self.warning = M.WARNING_SECONDS
    self.plan = {}
    self.wave_index = 0
    self.all_waves = false
    self.spawned = {} -- marker -> record (never persisted verbatim)
    self.pending_markers = {} -- restored markers awaiting rebind()
    self.tombstones = {} -- marker -> true (removed for good)
    self.completed = {} -- bounded already-finished event ids
    self.spawned_count = 0
    self.marker_seq = 0
    self.skipped = {}
    self.opt_in = {}
    self.start_time = 0
    self.warning_until = 0
    self.next_wave_at = 0
    self.last_combat = 0
    self.handshake_unknown_since = nil
    self.end_reason = nil
    return self
end

function M.Executor.diag(self, reason)
    return {
        state = self.state,
        event_id = self.event_id,
        event_type = self.event_type,
        waves = self.wave_index,
        planned_waves = #self.plan,
        spawned = self.spawned_count,
        skipped = #self.skipped,
        end_reason = self.end_reason,
        reason = reason,
    }
end

--- Record an id as already finished (bounded ring).
function M.Executor.is_completed(self, event_id)
    if event_id == nil then
        return false
    end
    for _, id in ipairs(self.completed) do
        if id == event_id then
            return true
        end
    end
    return false
end

function M.Executor._complete(self, event_id)
    if event_id == nil or self:is_completed(event_id) then
        return
    end
    self.completed[#self.completed + 1] = event_id
    while #self.completed > M.COMPLETED_HISTORY do
        table.remove(self.completed, 1)
    end
end

local function next_marker(self)
    self.marker_seq = self.marker_seq + 1
    return tostring(self.event_id) .. "#" .. tostring(self.marker_seq)
end

local function announce_warning(self)
    if self.announce ~= nil then
        self.announce({
            kind = "warning",
            event_id = self.event_id,
            event_type = self.event_type,
            seconds = self.warning,
            target = self.target,
            shard = self.shard,
        })
    end
end

local function announce_start(self)
    if self.announce ~= nil then
        self.announce({
            kind = "start",
            event_id = self.event_id,
            event_type = self.event_type,
            target = self.target,
            shard = self.shard,
        })
    end
end

--- Accept a start action. Only the matching token starts; duplicates are no-ops
--- and a foreign token is ignored. An id that already finished is a replay and
--- is refused even after an explicit reset().
function M.Executor.start(self, action)
    if type(action) ~= "table" or action.event_id == nil then
        return false, "no-token"
    end
    if self:is_completed(action.event_id) then
        return false, "replay"
    end
    if self.state ~= "idle" then
        if action.event_id == self.event_id then
            return false, "duplicate"
        end
        return false, "token-mismatch"
    end
    self.event_id = action.event_id
    self.event_type = action.event_type or M.EVENT_INVASION
    self.shard = action.shard
    self.target = action.target
    self.warning = math.max(tonumber(action.warning) or M.WARNING_SECONDS, M.WARNING_SECONDS)
    self.plan = M.wave_plan(self.event_type)
    self.wave_index = 0
    self.all_waves = false
    self.spawned = {}
    self.pending_markers = {}
    self.tombstones = {}
    self.spawned_count = 0
    self.marker_seq = 0
    self.skipped = {}
    self.opt_in = {}
    self.start_time = self.now()
    self.warning_until = self.start_time + self.warning
    self.next_wave_at = self.warning_until
    self.last_combat = self.start_time
    self.handshake_unknown_since = nil
    self.end_reason = nil
    self.state = "warning"
    announce_warning(self)
    return true
end

--- Explicit new run: return to idle and remember the previous id as completed
-- so a very late duplicate of it can never be replayed. It does not remove live
-- entities; the integration layer owns teardown before a reset.
function M.Executor.reset(self)
    self:_complete(self.event_id)
    self.state = "idle"
    self.event_id = nil
    self.event_type = nil
    self.shard = nil
    self.target = nil
    self.plan = {}
    self.wave_index = 0
    self.all_waves = false
    self.spawned = {}
    self.pending_markers = {}
    self.tombstones = {}
    self.marker_seq = 0
    self.skipped = {}
    self.opt_in = {}
    self.handshake_unknown_since = nil
    self.end_reason = nil
    return true
end

local function spawn_wave(self, now)
    self.wave_index = self.wave_index + 1
    local wave = self.plan[self.wave_index]
    if wave == nil then
        self.all_waves = true
        return 0
    end
    local spawned = 0
    for i = 1, #wave do
        local entry = wave[i]
        local prefab = entry.prefab
        local point = self.find_point(self.target, M.SPAWN_RMIN, M.SPAWN_RMAX, M.SPAWN_ATTEMPTS)
        if point == nil then
            self.skipped[#self.skipped + 1] = { prefab = prefab, reason = "no-point", wave = self.wave_index }
        else
            local marker = next_marker(self)
            local reserved = true
            if self.budget ~= nil then
                local lease = self.budget:acquire(self.owner, marker, 1)
                if lease == nil then
                    reserved = false
                end
            end
            if not reserved then
                -- shared budget exhausted: stop this wave, skip the rest, no leak
                self.skipped[#self.skipped + 1] = { prefab = prefab, reason = "budget", wave = self.wave_index }
                break
            end
            -- The descriptor is passed through so the engine layer can apply the
            -- werebeast adapter instead of trying to spawn a werepig prefab.
            local entity = self.spawn(prefab, point, self.owner, entry)
            if entity == nil then
                -- valid spawn failure: release the reservation immediately
                if self.budget ~= nil then
                    self.budget:release(self.owner, marker)
                end
                self.skipped[#self.skipped + 1] = { prefab = prefab, reason = "spawn", wave = self.wave_index }
            else
                self.spawned[marker] = {
                    entity = entity,
                    prefab = prefab,
                    marker = marker,
                    mode = entry.mode,
                    no_reward = true,
                }
                self.spawned_count = self.spawned_count + 1
                spawned = spawned + 1
                if self.mark_owned ~= nil then
                    self.mark_owned(entity, self.owner, {
                        no_reward = true,
                        event_id = self.event_id,
                        marker = marker,
                        mode = entry.mode,
                        adapter = M.adapter_for(entry),
                    })
                end
            end
        end
    end
    return spawned
end

function M.Executor._teardown(self, reason, final_state)
    local removed = 0
    for _, rec in pairs(self.spawned) do
        self.remove(rec.entity)
        removed = removed + 1
    end
    if self.budget ~= nil then
        self.budget:release_owner(self.owner)
    end
    self.spawned = {}
    self:_complete(self.event_id)
    self.state = final_state
    self.end_reason = reason
    if self.announce ~= nil then
        self.announce({
            kind = "end",
            event_id = self.event_id,
            event_type = self.event_type,
            reason = reason,
            removed = removed,
        })
    end
    return self:diag(reason)
end

function M.Executor.cleanup(self, reason)
    if self.state == "done" or self.state == "cancelled" then
        return self:diag(self.end_reason)
    end
    return self:_teardown(reason or "cleanup", "done")
end

function M.Executor.cancel(self, reason)
    if self.state == "done" or self.state == "cancelled" then
        return self:diag(self.end_reason)
    end
    return self:_teardown(reason or "cancelled", "cancelled")
end

function M.Executor.finish(self, reason)
    if self.state == "done" or self.state == "cancelled" then
        return self:diag(self.end_reason)
    end
    return self:_teardown(reason or "finished", "done")
end

--- Note that a valid combat happened (or that a newcomer attacked the event).
--- Refreshes the idle-cleanup timer; registering a participant adds NO waves.
function M.Executor.note_combat(self, player_id, now)
    if self.state ~= "warning" and self.state ~= "active" then
        return false
    end
    self.last_combat = now or self.now()
    if player_id ~= nil and self.opt_in[player_id] == nil then
        self.opt_in[player_id] = true
    end
    return true
end

--- Advance the lifecycle.
-- ctx = { execution_ready = bool, target_valid = bool, any_player_valid = bool }
function M.Executor.update(self, now, ctx)
    now = now or self.now()
    ctx = ctx or {}
    if self.state == "idle" or self.state == "done" or self.state == "cancelled" then
        return self:diag(self.end_reason)
    end

    -- Target / ghost readiness is checked BEFORE every transition and spawn,
    -- including the warning -> active transition. A target that vanished or
    -- ghosted at the 30s boundary must spawn zero.
    if ctx.target_valid == false or ctx.any_player_valid == false then
        return self:cleanup("target-invalid")
    end

    -- Shard execution stays optional until the handshake is acknowledged. While
    -- the handshake is unknown the prewarning clock must NOT age: on recovery we
    -- restart a full, actually-readable warning window so the first spawn never
    -- happens immediately after a long unknown-handshake gap.
    if ctx.execution_ready == false then
        if self.handshake_unknown_since == nil then
            self.handshake_unknown_since = now
        end
        return self:diag("no-handshake")
    end
    if self.handshake_unknown_since ~= nil then
        self.handshake_unknown_since = nil
        self.start_time = now
        self.last_combat = now
        self.warning_until = now + self.warning
        self.next_wave_at = self.warning_until
        announce_warning(self)
        return self:diag("handshake-recovered")
    end

    if self.state == "warning" then
        if now >= self.warning_until then
            self.state = "active"
            self.next_wave_at = now
            announce_start(self)
            spawn_wave(self, now)
            self.next_wave_at = now + M.WAVE_DELAY
            if self.wave_index >= #self.plan then
                self.all_waves = true
            end
        end
        return self:diag()
    end

    -- active
    if now - self.start_time >= M.EVENT_LIFETIME then
        return self:cleanup("lifetime")
    end
    if now - self.last_combat >= M.CLEANUP_IDLE then
        return self:cleanup("no-combat")
    end
    if not self.all_waves and now >= self.next_wave_at then
        spawn_wave(self, now)
        self.next_wave_at = now + M.WAVE_DELAY
        if self.wave_index >= #self.plan then
            self.all_waves = true
        end
    end
    return self:diag()
end

--------------------------------------------------------------------------
-- Ownership: marker removal, rebind and budget re-acquisition
--------------------------------------------------------------------------

local function pending_index(self, marker)
    for i = 1, #self.pending_markers do
        if self.pending_markers[i] == marker then
            return i
        end
    end
    return nil
end

function M.Executor._remove_pending(self, marker)
    local i = pending_index(self, marker)
    if i == nil then
        return false
    end
    table.remove(self.pending_markers, i)
    return true
end

--- Integration hook: an event-owned entity died or was removed. Releases its
-- budget lease immediately, drops the record and tombstones the marker so a
-- stale rebind can never resurrect it. Idempotent: the second call is a no-op.
function M.Executor.entity_removed(self, marker)
    if marker == nil then
        return false
    end
    marker = tostring(marker)
    if self.tombstones[marker] then
        return false
    end
    local rec = self.spawned[marker]
    local was_pending = self:_remove_pending(marker)
    if rec == nil and not was_pending then
        return false
    end
    if rec ~= nil then
        self.spawned[marker] = nil
        if self.budget ~= nil then
            self.budget:release(self.owner, marker)
        end
    end
    self.tombstones[marker] = true
    return true
end

--- Re-associate a restored live entity with its persisted marker. Only known
-- persisted markers are accepted; a foreign or already-bound marker is refused.
-- The budget lease is re-acquired exactly once (or the rebind fails, so no
-- phantom lease is ever created).
function M.Executor.rebind(self, marker, entity)
    if marker == nil or entity == nil then
        return false, "bad-args"
    end
    marker = tostring(marker)
    if self.tombstones[marker] then
        return false, "removed"
    end
    if self.spawned[marker] ~= nil then
        return false, "duplicate"
    end
    if not self:_remove_pending(marker) then
        return false, "foreign"
    end
    if self.budget ~= nil then
        local lease = self.budget:acquire(self.owner, marker, 1)
        if lease == nil then
            -- put it back so a later retry can still bind it
            self.pending_markers[#self.pending_markers + 1] = marker
            return false, "budget"
        end
    end
    self.spawned[marker] = { entity = entity, marker = marker, no_reward = true, restored = true }
    return true
end

--- Whether an entity belongs to this event (integration uses it to suppress
--- loot / reward counting for event-owned units).
function M.Executor.is_event_owned(self, entity)
    if entity == nil then
        return false
    end
    for _, rec in pairs(self.spawned) do
        if rec.entity == entity then
            return true
        end
    end
    return false
end

function M.Executor.owned_count(self)
    local n = 0
    for _ in pairs(self.spawned) do
        n = n + 1
    end
    return n
end

--------------------------------------------------------------------------
-- Persistence: relative durations + phase (never absolute GetTime facts)
--------------------------------------------------------------------------

local function sorted_keys(t)
    local out = {}
    for k in pairs(t) do
        out[#out + 1] = k
    end
    table.sort(out)
    return out
end

--- Persist durable facts only: never raw Lua userdata. Entities are re-bound
-- after a load via their persisted markers. Every time value is stored as a
-- RELATIVE remaining duration, so a process restart that resets GetTime cannot
-- resurrect or fast-forward the event.
function M.Executor.serialize(self)
    local now = self.now()
    local markers = sorted_keys(self.spawned)
    local pending = {}
    for i, m in ipairs(self.pending_markers) do
        pending[i] = m
    end
    local tombs = sorted_keys(self.tombstones)
    local completed = {}
    for i, id in ipairs(self.completed) do
        completed[i] = id
    end
    local phase = self.state
    if phase == "done" or phase == "cancelled" then
        phase = "idle"
    end
    return {
        version = M.EVENT_SAVE_VERSION,
        event_id = self.event_id,
        event_type = self.event_type,
        phase = phase,
        wave_index = self.wave_index,
        spawned_count = self.spawned_count,
        all_waves = self.all_waves,
        markers = markers,
        pending_markers = pending,
        tombstones = tombs,
        completed = completed,
        warning = self.warning,
        target = self.target,
        shard = self.shard,
        owner = self.owner,
        remaining_warning = self.warning_until - now,
        remaining_lifetime = M.EVENT_LIFETIME - (now - self.start_time),
        remaining_idle = M.CLEANUP_IDLE - (now - self.last_combat),
        remaining_wave_delay = self.next_wave_at - now,
        handshake_pending = self.handshake_unknown_since ~= nil,
    }
end

--- Restore the executor from a snapshot. Accepts the new (v2) relative-duration
-- shape and the legacy (v1) shape, which is migrated SAFELY: a warning-phase
-- event stays in warning (never jumps to active), and all clocks restart from
-- now. An event whose lifetime already elapsed while unloaded is marked done so
-- it never suddenly spawns on restart.
function M.Executor.deserialize(self, data)
    if type(data) ~= "table" then
        return false, "no-data"
    end
    local version = data.version
    local legacy = (version == M.EVENT_SAVE_VERSION_LEGACY)
    if version ~= M.EVENT_SAVE_VERSION and not legacy then
        return false, "version"
    end

    self.event_id = data.event_id
    self.event_type = data.event_type or M.EVENT_INVASION
    self.wave_index = tonumber(data.wave_index) or 0
    self.spawned_count = tonumber(data.spawned_count) or 0
    self.target = data.target
    self.shard = data.shard
    self.owner = data.owner or self.owner
    self.warning = math.max(tonumber(data.warning) or M.WARNING_SECONDS, M.WARNING_SECONDS)
    self.plan = M.wave_plan(self.event_type)
    self.spawned = {}
    self.skipped = {}
    self.opt_in = {}
    self.tombstones = {}
    if type(data.tombstones) == "table" then
        for _, m in ipairs(data.tombstones) do
            self.tombstones[tostring(m)] = true
        end
    end

    -- Restore the bounded completed-token history so delayed duplicate actions
    -- can never replay an already-finished id across a restart.
    self.completed = {}
    if type(data.completed) == "table" then
        for _, id in ipairs(data.completed) do
            if type(id) == "string" then
                self.completed[#self.completed + 1] = id
            end
        end
    end

    -- Marker pool: both live markers and previously-pending markers are
    -- rebindable; tombstoned markers are filtered out.
    local pool, seen = {}, {}
    local function add(m)
        m = tostring(m)
        if seen[m] or self.tombstones[m] then
            return
        end
        seen[m] = true
        pool[#pool + 1] = m
    end
    if type(data.pending_markers) == "table" then
        for _, m in ipairs(data.pending_markers) do
            add(m)
        end
    end
    if type(data.markers) == "table" then
        for _, m in ipairs(data.markers) do
            add(m)
        end
    end
    self.pending_markers = pool

    self.all_waves = data.all_waves == true or (self.wave_index >= #self.plan)
    self.handshake_unknown_since = (data.handshake_pending == true) and self.now() or nil

    local now = self.now()
    local phase = legacy and data.state or data.phase

    if legacy then
        -- v1 stored absolute start_time (GetTime origin may differ) and had no
        -- phase field for the warning. Restart every clock from now, and keep a
        -- warning-phase snapshot in warning.
        self.start_time = now
        self.last_combat = now
        self.warning_until = now + self.warning
        self.next_wave_at = now + M.WAVE_DELAY
        if phase == "warning" then
            self.state = "warning"
            self.next_wave_at = self.warning_until
        elseif phase == "active" then
            self.state = "active"
        else
            self.state = "idle"
        end
        return true
    end

    local rem_warn = tonumber(data.remaining_warning) or 0
    local rem_life = tonumber(data.remaining_lifetime) or 0
    local rem_idle = tonumber(data.remaining_idle) or 0
    local rem_wave = tonumber(data.remaining_wave_delay) or 0

    if phase == "warning" then
        self.state = "warning"
        if rem_warn < 0 then
            rem_warn = 0
        end
        self.warning_until = now + rem_warn
        self.next_wave_at = self.warning_until
        self.start_time = now
        self.last_combat = now
    elseif phase == "active" then
        if rem_life <= 0 then
            -- Cleanly expired while no shard was running: never spawn on restart.
            self.state = "done"
            self.end_reason = "expired"
            self.start_time = now
            self.last_combat = now
            self.next_wave_at = now
        else
            self.state = "active"
            self.start_time = now - (M.EVENT_LIFETIME - rem_life)
            if rem_idle <= 0 then
                self.last_combat = now - M.CLEANUP_IDLE
            else
                self.last_combat = now - (M.CLEANUP_IDLE - rem_idle)
            end
            self.warning_until = now
            self.next_wave_at = (rem_wave > 0) and (now + rem_wave) or now
        end
    else
        self.state = "idle"
        self.start_time = now
        self.last_combat = now
        self.warning_until = now
        self.next_wave_at = now
    end
    return true
end

return M
