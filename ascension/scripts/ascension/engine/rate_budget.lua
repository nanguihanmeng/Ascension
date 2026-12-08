-- Ascension engine module: rate budget (token bucket) for placement/queries.
-- Lua 5.1 compatible. No engine dependency; the clock and every engine call are
-- injected. No globals are written.
--
-- This is deliberately SEPARATE from `ascension.budgets`: `budgets` only leases
-- durable CAPACITY (32 entities / 64 FX) and knows nothing about time. This
-- module owns the TIME dimension: a bounded token bucket so the optional event
-- runtime can never exceed a documented call rate even when a single frame would
-- otherwise fire many placement/spawn attempts.
--
-- Documented ceilings (per shard, shared):
--   * QUERY_RATE = 8 geometry/placement queries per second
--   * SPAWN_RATE = 4 of OUR gameplay spawns per second
-- Burst equals the rate (at most ~1 second of accumulation) so a single frame
-- can never spend more than one second's worth of allowance.
--
-- The bucket must decorate the ACTUAL engine call: a caller obtains a token and
-- only then performs the real work. `guard_query` / `guard_spawn` enforce that
-- ordering so stats can never report a limit while the underlying call runs
-- unthrottled.

local M = {}

M.QUERY_RATE = 8
M.SPAWN_RATE = 4

-- Geometry contract shared with the M3 boss-assembly job (wired later): our
-- positional queries never exceed this radius, and always filter by a bounded
-- tag set rather than scanning the whole world.
M.QUERY_RADIUS = 30
M.QUERY_MAX_RESULTS = 24
M.QUERY_TAGS = {
    "player",
    "playerghost",
    "hound",
    "spider",
    "bat",
    "pigman",
    "structure",
    "wall",
}

local function default_clock()
    local fn = rawget(_G, "GetTime")
    if type(fn) == "function" then
        return fn()
    end
    if os ~= nil and type(os.clock) == "function" then
        return os.clock()
    end
    return 0
end

local function valid_count(n)
    if type(n) ~= "number" then
        return false
    end
    if n ~= n or n < 1 then
        return false
    end
    if n == math.huge or n == -math.huge then
        return false
    end
    if n ~= math.floor(n) then
        return false
    end
    return true
end
M.valid_count = valid_count

--- Clamp / validate a requested query radius against the documented ceiling.
-- Returns (radius, tags, max_results) or (nil, reason).
function M.query_geometry(radius)
    local r = tonumber(radius)
    if r == nil then
        r = M.QUERY_RADIUS
    end
    if r <= 0 then
        return nil, "radius"
    end
    if r > M.QUERY_RADIUS then
        return nil, "radius"
    end
    return r, M.QUERY_TAGS, M.QUERY_MAX_RESULTS
end

local function bucket(rate, burst)
    return { rate = rate, burst = burst, tokens = burst }
end

local function owner_slot(self, owner)
    local key = tostring(owner or "anonymous")
    local slot = self.owners[key]
    if slot == nil then
        slot = { query_used = 0, query_refused = 0, spawn_used = 0, spawn_refused = 0 }
        self.owners[key] = slot
    end
    return slot
end

--- Create a rate budget.

-- opts.query_rate   : default M.QUERY_RATE
-- opts.spawn_rate   : default M.SPAWN_RATE
-- opts.query_burst  : default = query_rate
-- opts.spawn_burst  : default = spawn_rate
function M.new(opts)
    opts = opts or {}
    local query_rate = tonumber(opts.query_rate) or M.QUERY_RATE
    local spawn_rate = tonumber(opts.spawn_rate) or M.SPAWN_RATE
    if query_rate <= 0 then
        query_rate = M.QUERY_RATE
    end
    if spawn_rate <= 0 then
        spawn_rate = M.SPAWN_RATE
    end
    local query_burst = tonumber(opts.query_burst) or query_rate
    local spawn_burst = tonumber(opts.spawn_burst) or spawn_rate
    if query_burst < 1 then
        query_burst = 1
    end
    if spawn_burst < 1 then
        spawn_burst = 1
    end

    local self = {
        clock = opts.clock or default_clock,
        query_bucket = bucket(query_rate, query_burst),
        spawn_bucket = bucket(spawn_rate, spawn_burst),
        last = nil,
        query_total = 0,
        query_refused = 0,
        spawn_total = 0,
        spawn_refused = 0,
        owners = {},
    }
    self.last = self.clock()
    return setmetatable(self, { __index = M })
end

--- Refill both buckets up to `now`. A backwards clock (process restart that
-- resets GetTime) is clamped to zero elapsed time, never a negative refill.
function M.refill(self, now)
    if now == nil then
        now = self.clock()
    end
    if self.last == nil then
        self.last = now
        return
    end
    local dt = now - self.last
    if dt < 0 then
        dt = 0
    end
    if dt == 0 then
        return
    end
    self.last = now
    local qb = self.query_bucket
    qb.tokens = math.min(qb.burst, qb.tokens + dt * qb.rate)
    local sb = self.spawn_bucket
    sb.tokens = math.min(sb.burst, sb.tokens + dt * sb.rate)
end

--- Try to spend one query token. Returns true/false. Never raises.
function M.TryQuery(self, owner, now)
    M.refill(self, now)
    local slot = owner_slot(self, owner)
    local qb = self.query_bucket
    if qb.tokens >= 1 then
        qb.tokens = qb.tokens - 1
        self.query_total = self.query_total + 1
        slot.query_used = slot.query_used + 1
        return true
    end
    self.query_refused = self.query_refused + 1
    slot.query_refused = slot.query_refused + 1
    return false
end

--- Try to spend `count` spawn tokens (default 1). Returns true/false.
function M.TrySpawn(self, owner, count, now)
    if now == nil and type(count) == "number" and count > 1000 then
        -- defensive: caller passed (owner, now) with no count
        now = count
        count = 1
    end
    if count == nil then
        count = 1
    end
    if not valid_count(count) then
        owner_slot(self, owner).spawn_refused = owner_slot(self, owner).spawn_refused + 1
        self.spawn_refused = self.spawn_refused + 1
        return false
    end
    M.refill(self, now)
    local slot = owner_slot(self, owner)
    local sb = self.spawn_bucket
    if sb.tokens >= count then
        sb.tokens = sb.tokens - count
        self.spawn_total = self.spawn_total + count
        slot.spawn_used = slot.spawn_used + count
        return true
    end
    self.spawn_refused = self.spawn_refused + 1
    slot.spawn_refused = slot.spawn_refused + 1
    return false
end

-- Lowercase aliases (documented both ways for the assembly job).
M.try_query = M.TryQuery
M.try_spawn = M.TrySpawn

--- Decorate an ACTUAL engine call with the query rate. `fn` runs ONLY when a
-- token was obtained; the refused case returns (nil, "rate"). This is the
-- no-fake-metrics entry point: the real call is either run under the limit or
-- not run at all.
function M.guard_query(self, owner, now, fn)
    if type(now) == "function" and fn == nil then
        fn = now
        now = nil
    end
    if not M.TryQuery(self, owner, now) then
        return nil, "rate"
    end
    if type(fn) ~= "function" then
        return true
    end
    return fn()
end

--- Decorate an ACTUAL spawn with the spawn rate. `fn` runs only when tokens
-- were obtained. Returns (nil, "rate") when refused.
function M.guard_spawn(self, owner, count, now, fn)
    if type(now) == "function" and fn == nil then
        fn = now
        now = nil
    elseif type(count) == "function" and fn == nil then
        fn = count
        count = 1
    end
    if not M.TrySpawn(self, owner, count or 1, now) then
        return nil, "rate"
    end
    if type(fn) ~= "function" then
        return true
    end
    return fn()
end

--- The geometry descriptor consumed by the M3 boss-assembly job. Always the
-- bounded radius / filtered tags; never an unlimited world scan.
function M.QueryGeometry(self)
    local r, tags, maxn = M.query_geometry(M.QUERY_RADIUS)
    return { radius = r, tags = tags, max_results = maxn }
end

--- Snapshot of real usage and refusals (never fabricated).
function M.stats(self)
    local owners = {}
    for key, slot in pairs(self.owners) do
        owners[key] = {
            query_used = slot.query_used,
            query_refused = slot.query_refused,
            spawn_used = slot.spawn_used,
            spawn_refused = slot.spawn_refused,
        }
    end
    return {
        query = {
            rate = self.query_bucket.rate,
            burst = self.query_bucket.burst,
            tokens = self.query_bucket.tokens,
            used = self.query_total,
            refused = self.query_refused,
        },
        spawn = {
            rate = self.spawn_bucket.rate,
            burst = self.spawn_bucket.burst,
            tokens = self.spawn_bucket.tokens,
            used = self.spawn_total,
            refused = self.spawn_refused,
        },
        owners = owners,
        now = self.last,
    }
end

return M
