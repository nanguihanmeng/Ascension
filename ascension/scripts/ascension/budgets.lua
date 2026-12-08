-- Ascension pure-Lua module: budgets, leases and bounded queries.
-- Lua 5.1 compatible. No engine dependency. Pure logic; the engine adapter
-- (next stage) feeds it owner ids and entity lists.
--
-- Every temporary object the Mod creates is registered as a lease owned by an
-- owner (a boss/encounter id). Releasing an owner releases ALL its leases
-- regardless of geometry: cleanup must never depend on an object being near the
-- caster, so an entity that drifted or teleported away is still reclaimed.

local M = {}

-- A cost must be a positive, finite, whole number. Anything else is refused
-- rather than coerced, so budget totals can never drift.
local function valid_cost(cost)
    if type(cost) ~= "number" then
        return false
    end
    if cost ~= cost then
        return false
    end -- NaN
    if cost < 1 then
        return false
    end
    if cost == math.huge or cost == -math.huge then
        return false
    end
    if cost ~= math.floor(cost) then
        return false
    end
    return true
end
M.valid_cost = valid_cost

--- Create a budget manager.
-- opts.global_cap : max total leases (default 64)
-- opts.per_owner_cap : max leases per owner (default 16)
-- opts.reserved : table key -> max concurrent leases for that key (nil = 1)
function M.new(opts)
    opts = opts or {}
    local self = {
        global_cap = opts.global_cap or 64,
        per_owner_cap = opts.per_owner_cap or 16,
        reserved = opts.reserved or {},
        leases = {}, -- key(owner) -> { [key] = cost }
        owner_count = {}, -- owner -> active leased cost
        key_count = {}, -- key -> active leased cost
        total = 0,
    }

    local function key_for(owner, key)
        return tostring(owner) .. "\0" .. tostring(key)
    end

    --- Try to reserve a lease. Returns lease id on success, or nil + reason.
    -- A duplicate (owner, key) is REJECTED with "already-held" and mirrored as
    -- nil, so callers cannot accidentally treat a refusal as a fresh lease.
    function self:acquire(owner, key, cost)
        owner = tostring(owner)
        key = tostring(key)
        if cost == nil then
            cost = 1
        end
        if not valid_cost(cost) then
            return nil, "bad-cost"
        end
        if self.leases[owner] ~= nil and self.leases[owner][key] ~= nil then
            return nil, "already-held"
        end
        if self.total + cost > self.global_cap then
            return nil, "global-cap"
        end
        if (self.owner_count[owner] or 0) + cost > self.per_owner_cap then
            return nil, "owner-cap"
        end
        local cap = self.reserved[key]
        if cap ~= nil and (self.key_count[key] or 0) + cost > cap then
            return nil, "key-cap"
        end
        self.leases[owner] = self.leases[owner] or {}
        self.leases[owner][key] = cost
        self.owner_count[owner] = (self.owner_count[owner] or 0) + cost
        self.key_count[key] = (self.key_count[key] or 0) + cost
        self.total = self.total + cost
        return key_for(owner, key)
    end

    --- Cost currently held by one lease, or nil when not held.
    function self:cost_of(owner, key)
        local held = self.leases[tostring(owner)]
        if held == nil then
            return nil
        end
        return held[tostring(key)]
    end

    --- Release one specific lease, decrementing exactly its recorded cost.
    function self:release(owner, key)
        owner = tostring(owner)
        key = tostring(key)
        local held = self.leases[owner]
        if held == nil or held[key] == nil then
            return false
        end
        local cost = held[key]
        held[key] = nil
        self.owner_count[owner] = (self.owner_count[owner] or cost) - cost
        self.key_count[key] = (self.key_count[key] or cost) - cost
        self.total = self.total - cost
        if self.owner_count[owner] <= 0 then
            self.owner_count[owner] = nil
            self.leases[owner] = nil
        end
        if self.key_count[key] <= 0 then
            self.key_count[key] = nil
        end
        return true
    end

    --- Release every lease owned by `owner`. Geometry-independent.
    -- Returns the number of distinct leases released. Budget totals are
    -- decremented by the exact summed cost.
    function self:release_owner(owner)
        owner = tostring(owner)
        local held = self.leases[owner]
        if held == nil then
            return 0
        end
        local n = 0
        for key, cost in pairs(held) do
            self.key_count[key] = (self.key_count[key] or cost) - cost
            if self.key_count[key] <= 0 then
                self.key_count[key] = nil
            end
            self.total = self.total - cost
            n = n + 1
        end
        self.leases[owner] = nil
        self.owner_count[owner] = nil
        return n
    end

    function self:has(owner, key)
        local held = self.leases[tostring(owner)]
        return (held ~= nil and held[tostring(key)] ~= nil) or false
    end

    function self:owner_total(owner)
        return self.owner_count[tostring(owner)] or 0
    end

    function self:key_total(key)
        return self.key_count[tostring(key)] or 0
    end

    function self:owners()
        local list = {}
        for owner in pairs(self.leases) do
            table.insert(list, owner)
        end
        table.sort(list)
        return list
    end

    return self
end

--- Bounded radius query over a caller-provided entity list.
-- ents: array of { x=, z=, id= } (or any table with x/z). Never touches world.
-- Returns up to max_n nearest within radius, deterministic ordering by
-- (distance, id) so results do not depend on entity iteration order.
function M.query_radius(ents, x, z, radius, max_n)
    max_n = max_n or 16
    local r2 = radius * radius
    local hits = {}
    for i = 1, #ents do
        local e = ents[i]
        local dx = (e.x or 0) - x
        local dz = (e.z or 0) - z
        local d2 = dx * dx + dz * dz
        if d2 <= r2 then
            table.insert(hits, { e = e, d2 = d2, id = tostring(e.id or i) })
        end
    end
    table.sort(hits, function(a, b)
        if a.d2 == b.d2 then
            return a.id < b.id
        end
        return a.d2 < b.d2
    end)
    local out = {}
    for i = 1, math.min(max_n, #hits) do
        out[i] = hits[i].e
    end
    return out
end

--- Bounded spawn-point search. Attempts a hard maximum of `max_attempts`
-- candidate offsets (deterministic sequence); returns the first position the
-- caller's can_place predicate accepts, or nil. Never deletes/moves objects.
-- `rng` is injected: a function () -> [0,1). Deterministic when rng is.
function M.find_spawn_point(cx, cz, radius, max_attempts, can_place, rng)
    max_attempts = max_attempts or 8
    local rnd = rng or function()
        return 0.5
    end
    for attempt = 1, max_attempts do
        local angle = (attempt - 1) * (2 * math.pi / max_attempts) + rnd() * (2 * math.pi / max_attempts)
        local r = radius * (0.35 + 0.65 * rnd())
        local x = cx + math.cos(angle) * r
        local z = cz + math.sin(angle) * r
        if can_place(x, z, attempt) then
            return { x = x, z = z, attempt = attempt }
        end
    end
    return nil
end

--- Generic cleanable registry: register entities with an owner so a single
-- remove-owner call reaps them even if the engine lost spatial tracking.
function M.new_owner_registry()
    local self = { owners = {} }
    function self:track(owner, entity)
        owner = tostring(owner)
        self.owners[owner] = self.owners[owner] or {}
        table.insert(self.owners[owner], entity)
        return entity
    end
    function self:untrack(owner, entity)
        local list = self.owners[tostring(owner)]
        if list == nil then
            return false
        end
        for i = #list, 1, -1 do
            if list[i] == entity then
                table.remove(list, i)
                return true
            end
        end
        return false
    end
    function self:reap(owner)
        local list = self.owners[tostring(owner)]
        if list == nil then
            return 0
        end
        local n = #list
        self.owners[tostring(owner)] = nil
        return n, list
    end
    function self:count(owner)
        local list = self.owners[tostring(owner)]
        return list and #list or 0
    end
    return self
end

return M
