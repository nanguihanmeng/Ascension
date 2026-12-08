-- Ascension engine module: world progression + shard-sync state.
-- Lua 5.1 compatible. No engine dependency (pure state machine + payloads).
--
-- Rules encoded here:
--   * five-day adoption is persisted; a restart never re-grants it;
--   * the world's REAL stage and the Mod's ADOPTED mechanics stage are separate;
--   * `world_growth = false` removes ONLY the numeric contribution - the
--     unlocked skill stage still progresses independently;
--   * an unknown shard state BLOCKS new events instead of fabricating progress;
--   * only the MASTER SHARD (`TheWorld.ismastershard`) is canonical. Every
--     simulation shard may be authoritative for its own sim, but only the
--     master shard's summary is canonical; a cave starts UNKNOWN and adopts it.
--
-- Public construction returns an object whose methods are reachable with the

-- `new` returned a bare table, so `w:on_world_day(...)` raised
-- "attempt to call method (a nil value)".

local C = require("ascension.constants")
local P = require("ascension.progression")

local M = {}

--- Build a world-state object.
-- deps.is_master : true when this object runs on the canonical master shard.

--   world component always passes the verified shard role explicitly.
-- deps.log       : optional logging sink.
function M.new(cfg, deps)
    deps = deps or {}
    local is_master = deps.is_master ~= false
    local self = {
        cfg = cfg,
        log = deps.log,
        version = C.SAVE_VERSION,
        world_day = 1,
        adopted = false,
        adoption_start_day = nil,
        last_announce_stage = nil,
        -- A master shard knows its own canonical state; a cave starts unknown
        -- and must adopt a valid master summary before it may start events.
        known = is_master,
        is_master = is_master,
        master_seen = false,
        master_day = nil,
        master_stage = nil,
        master_world_stage = nil,
        master_growth = nil,
    }
    return setmetatable(self, { __index = M })
end

function M.onboarding_days(self)
    return (self.cfg and self.cfg.onboarding_days) or C.ADOPTION_DAYS
end

--- Record the current world day. First observation starts the adoption window.
-- Returns true when the day advanced.
function M.on_world_day(self, day)
    if type(day) ~= "number" or day < 1 then
        return false
    end
    day = math.floor(day)
    local advanced = day > self.world_day
    if not self.adopted then
        self.adopted = true
        self.adoption_start_day = day
    end
    if day > self.world_day then
        self.world_day = day
    end
    return advanced
end

function M.elapsed(self)
    if not self.adopted or self.adoption_start_day == nil then
        return 0
    end
    local e = self.world_day - self.adoption_start_day
    if e < 0 then
        e = 0
    end
    return e
end

--- The world's real stage (independent of adoption and of world_growth).
function M.world_stage(self)
    return P.stage_index(self.world_day) or 1
end

--- The stage the Mod may actually use as a mechanic source (after adoption).
-- On a non-master shard the canonical master stage wins; while a cave has no
-- canonical summary yet it reports W1 rather than inventing progress.
function M.mechanics_stage(self)
    if self.master_seen and self.master_stage ~= nil and self.known then
        return self.master_stage
    end
    if not self.is_master and not self.known then
        return 1
    end
    if not self.adopted then
        return 1
    end
    return P.mechanics_stage(self.world_day, M.elapsed(self), M.onboarding_days(self)) or 1
end

--- Numerical growth contribution. Returns nil when world_growth is OFF, which
-- is the ONLY thing world_growth disables (the skill stage is unaffected).
-- On a non-master shard the canonical master growth is used, and a cave with no
-- summary yet contributes 0 (it never fabricates progress).
function M.growth(self)
    if self.cfg ~= nil and self.cfg.world_growth == false then
        return nil
    end
    if self.master_seen and self.known and self.master_growth ~= nil then
        return self.master_growth
    end
    if not self.is_master and not self.known then
        return 0
    end
    if not self.adopted then
        return 0
    end
    return P.effective_growth(self.world_day, M.elapsed(self), M.onboarding_days(self))
end

--- Announcement: fire once per NEW mechanic stage (never on day 1).
-- Only the master shard announces; a cave must not contradict the master.
function M.should_announce(self)
    if not self.is_master then
        return false, M.mechanics_stage(self)
    end
    local stage = M.mechanics_stage(self)
    if self.last_announce_stage == nil then
        self.last_announce_stage = stage
        return false, stage
    end
    if stage > self.last_announce_stage then
        self.last_announce_stage = stage
        return true, stage
    end
    return false, stage
end

--- Events (Mod casts, invasions) require a KNOWN canonical world state.
function M.can_start_event(self)
    return self.known == true
end

--- Canonical summary broadcast by the master shard.
function M.summary(self)
    return {
        version = self.version,
        day = self.world_day,
        world_stage = M.world_stage(self),
        mechanics_stage = M.mechanics_stage(self),
        growth = M.growth(self) or 0,
        adopted = self.adopted,
        adoption_start_day = self.adoption_start_day or 0,
        elapsed = M.elapsed(self),
        world_growth_on = not (self.cfg ~= nil and self.cfg.world_growth == false),
    }
end

--- Validate + adopt a canonical summary. Returns (true) or (false, reason).
-- A malformed summary makes the state UNKNOWN, which blocks new events until a
-- valid one arrives. Split from the payload decoding so it is directly testable.
function M.adopt_summary_table(self, data, from_master)
    if not from_master then
        return false, "not-master"
    end
    if
        type(data) ~= "table"
        or type(data.day) ~= "number"
        or data.day < 1
        or type(data.mechanics_stage) ~= "number"
        or data.mechanics_stage < 1
        or data.mechanics_stage > C.STAGE_COUNT
    then
        self.known = false
        if self.log ~= nil then
            self.log("ascension: unknown shard state, events blocked")
        end
        return false, "bad-summary"
    end
    self.master_seen = true
    self.known = true
    self.master_day = math.floor(data.day)
    self.master_stage = math.floor(data.mechanics_stage)
    if type(data.world_stage) == "number" then
        self.master_world_stage = math.floor(data.world_stage)
    end
    if type(data.growth) == "number" then
        self.master_growth = data.growth
    end
    if self.master_day > self.world_day then
        self.world_day = self.master_day
    end
    if not self.adopted then
        self.adopted = true
        local start = data.adoption_start_day
        if type(start) ~= "number" or start < 1 then
            start = self.world_day
        end
        self.adoption_start_day = math.floor(start)
    end
    return true
end

function M.apply_master_summary(self, data, from_master)
    return M.adopt_summary_table(self, data, from_master)
end

--------------------------------------------------------------------------
-- Shard RPC wire contract
--
-- The shard RPC serializer only guarantees PRIMITIVE arguments (numbers,
-- strings, booleans) - an arbitrary Lua table must NOT be shipped. The summary
-- is therefore flattened into an ordered list of primitives, and rebuilt with
-- explicit type validation on the receiving side.
--------------------------------------------------------------------------

--- Flatten the canonical summary into primitive positional args.
function M.summary_args(self)
    local s = M.summary(self)
    return self.version, -- 1 version (number)
        s.day, -- 2 day (number)
        s.world_stage, -- 3 world stage (number)
        s.mechanics_stage, -- 4 mechanics stage (number)
        s.growth, -- 5 growth (number)
        s.adopted and 1 or 0, -- 6 adopted (0/1)
        s.adoption_start_day, -- 7 adoption start day
        s.elapsed, -- 8 elapsed days
        s.world_growth_on and 1 or 0 -- 9 world_growth on (0/1)
end

--- Rebuild + validate a summary from primitive positional args.
-- Returns (true) or (false, reason). Any malformed value routes through
-- adopt_summary_table, which marks the state unknown and blocks events.
function M.apply_summary_args(
    self,
    from_master,
    version,
    day,
    world_stage,
    mechanics_stage,
    growth,
    adopted,
    adoption_start_day,
    elapsed,
    world_growth_on
)
    if not from_master then
        return false, "not-master"
    end
    if version ~= self.version then
        self.known = false
        if self.log ~= nil then
            self.log("ascension: shard summary version mismatch, resetting")
        end
        return false, "version"
    end
    if type(day) ~= "number" or type(mechanics_stage) ~= "number" then
        self.known = false
        if self.log ~= nil then
            self.log("ascension: unknown shard state, events blocked")
        end
        return false, "bad-summary"
    end
    return M.adopt_summary_table(self, {
        version = version,
        day = day,
        world_stage = world_stage,
        mechanics_stage = mechanics_stage,
        growth = growth,
        adopted = (adopted == 1 or adopted == true),
        adoption_start_day = adoption_start_day,
        elapsed = elapsed,
        world_growth_on = (world_growth_on == 1 or world_growth_on == true),
    }, true)
end

function M.serialize(self)
    return {
        version = self.version,
        world_day = self.world_day,
        adopted = self.adopted,
        adoption_start_day = self.adoption_start_day or 0,
        last_announce_stage = self.last_announce_stage or 0,
    }
end

--- Restore persisted state. A version mismatch resets the Mod contribution
-- deliberately (adoption re-arms) instead of double-applying anything.
function M.deserialize(self, data)
    if type(data) ~= "table" then
        return false, "no-data"
    end
    if data.version ~= self.version then
        if self.log ~= nil then
            self.log("ascension: save version mismatch, resetting world state")
        end
        return false, "version"
    end
    self.world_day = math.max(1, math.floor(tonumber(data.world_day) or 1))
    self.adopted = data.adopted == true
    self.adoption_start_day = tonumber(data.adoption_start_day) or nil
    if self.adoption_start_day ~= nil and self.adoption_start_day < 1 then
        self.adoption_start_day = 1
    end
    self.last_announce_stage = (tonumber(data.last_announce_stage) or 0)
    if self.last_announce_stage == 0 then
        self.last_announce_stage = nil
    end
    return true
end

return M
