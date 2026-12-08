-- Track the players, growth lock and persistence of a native Boss encounter.
local C = require("ascension.constants")
local M = {}

M.CONFIRM_WINDOW = 5.0
M.MAX_PARTICIPANTS = 4
M.B01_MAX_PARTICIPANTS = C.B01_MP_CAP_PLAYERS
M.B01_LATE_JOIN_STABLE = 5.0
M.B01_ENGAGE_RADIUS = 40.0
M.QUIET_EXIT = 30.0
M.EPS = 1e-9

local function finite_number(value)
    return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function M.new(opts)
    local deps = opts.deps or {}
    return setmetatable({
        cfg = opts.cfg,
        boss_id = opts.boss_id,
        now = deps.now or function()
            return 0
        end,
        rng = deps.rng or math.random,
        b01 = C.B01_BOSS_IDS[opts.boss_id] == true,
        state = "idle",
        participants = {},
        targets = {},
        order = {},
        counted_ids = {},
        late_pending = {},
        late_order = {},
        n_participants = 0,
        confirm_until = 0,
        resume_pending = false,
        resume_until = 0,
        last_participant_time = 0,
        -- Preserve durable scalar fields from earlier saves without replaying attacks.
        chain_len = 0,
        cast_count = 0,
    }, { __index = M })
end

function M.tracking_enabled(self)
    local cfg = self.cfg
    if cfg == nil or cfg.enabled == false then
        return false
    end
    -- World growth feeds boss stats only when the class growth toggle is on too.
    if cfg.world_growth ~= false and cfg.boss_growth ~= false then
        return true
    end
    -- The participant coefficient is INDEPENDENT of every growth toggle.
    if cfg.multiplayer_scaling ~= false then
        return true
    end
    -- A bonus reward needs to know that a REAL player actually fought the boss,
    -- so the kill can never be rewarded from an unengaged corpse.
    if cfg.bonus_rewards == true then
        return true
    end
    return false
end

--- Participant cap for this encounter. Only B01 raises it to six.
function M.participant_cap(self)
    if self.b01 then
        return M.B01_MAX_PARTICIPANTS
    end
    return M.MAX_PARTICIPANTS
end

local function participant_position(ent)
    if ent == nil then
        return nil, nil
    end
    if type(ent.GetPosition) == "function" then
        local ok, p = pcall(ent.GetPosition, ent)
        if ok and type(p) == "table" and finite_number(p.x) and finite_number(p.z) then
            return p.x, p.z
        end
    end
    if ent.Transform ~= nil and type(ent.Transform.GetWorldPosition) == "function" then
        local ok, x, _, z = pcall(ent.Transform.GetWorldPosition, ent.Transform)
        if ok and finite_number(x) and finite_number(z) then
            return x, z
        end
    end
    if finite_number(ent.x) and finite_number(ent.z) then
        return ent.x, ent.z
    end
    return nil, nil
end

--- Stable identity for the per-fight counted set. A real player userid wins, so
-- a respawn / reconnect with a NEW entity instance is still the same counted

-- token only keeps in-process bookkeeping correct. Only the first two forms are
-- serializable and are the only ones ever written to a save.
local function participant_identity(entity)
    if entity == nil then
        return nil
    end
    local uid = entity.userid
    if type(uid) == "string" and uid ~= "" then
        return "userid:" .. uid
    end
    if type(uid) == "number" then
        return "userid:" .. tostring(uid)
    end
    if entity.GUID ~= nil then
        return "guid:" .. tostring(entity.GUID)
    end
    return "inst:" .. tostring(entity)
end

local function serializable_identity(id)
    return type(id) == "string" and (id:sub(1, 7) == "userid:" or id:sub(1, 5) == "guid:")
end

local function order_has(order, entity)
    for i = 1, #(order or {}) do
        if order[i] == entity then
            return true
        end
    end
    return false
end

--- Genuine B01 participant check. A ghost / invalid / limbo / dead body is
-- never a participant, and a candidate outside the battlefield radius is
-- rejected WHEN BOTH sides expose coordinates. The caller is the genuine
-- combat-event path (`newcombattarget` / `attacked` / `onattackother` /
-- `onhitother` / the live official combat target), so presence here already
-- means a real combat event; no name/family guess is ever used.
-- Position-less mocks remain valid: distance is a bounded refinement, not a

function M.valid_participant(self, entity, boss_state)
    if entity == nil or type(entity.HasTag) ~= "function" then
        return false, "not-player"
    end
    if not entity:HasTag("player") then
        return false, "not-player"
    end
    if entity:HasTag("playerghost") then
        return false, "ghost"
    end
    if type(entity.IsInLimbo) == "function" and entity:IsInLimbo() then
        return false, "limbo"
    end
    if type(entity.IsValid) == "function" and not entity:IsValid() then
        return false, "invalid"
    end
    local health = entity.components and entity.components.health or nil
    if health ~= nil and type(health.IsDead) == "function" and health:IsDead() then
        return false, "dead"
    end
    local bs = boss_state or self._boss_state
    if bs ~= nil and finite_number(bs.x) and finite_number(bs.z) then
        local x, z = participant_position(entity)
        if x ~= nil and z ~= nil then
            local dx, dz = x - bs.x, z - bs.z
            local radius = M.B01_ENGAGE_RADIUS
            if dx * dx + dz * dz > radius * radius + M.EPS then
                return false, "too-far"
            end
        end
    end
    return true
end

--- Record a player as counted for THIS fight. A departure never clears it, so
-- the same person cannot raise the B01 lock a second time on return.
function M.mark_counted(self, entity)
    local id = participant_identity(entity)
    if id ~= nil then
        if self.counted_ids == nil then
            self.counted_ids = {}
        end
        self.counted_ids[id] = true
    end
    return id
end

--- Has this player already been counted in this fight (by stable identity)?
function M.is_counted(self, entity)
    local id = participant_identity(entity)
    return id ~= nil and self.counted_ids ~= nil and self.counted_ids[id] == true
end

--- Restore a player to the live participant/target sets WITHOUT counting them
-- again. Used for a return and for saved-fight participants.
function M.restore_participant(self, entity)
    if entity == nil then
        return false
    end
    self.participants[entity] = true
    self.targets[entity] = true
    if not order_has(self.order, entity) then
        table.insert(self.order, entity)
    end
    return true
end

--- Begin an encounter. Snapshots are taken here and locked on confirmation.
-- An encounter that genuinely ENDED (quiet exit / official-state cancel) may
-- be re-armed: the previous per-fight state is reset so a resumed fight starts
-- a fresh, correctly-locked encounter instead of being stuck on "ended".
-- A pending POST-LOAD resume (< remaining quiet) instead resumes the SAVED lock
-- without rescaling n.
function M.begin(self, participants, world)
    if not M.tracking_enabled(self) then
        self.state = "ended"
        self.ended_reason = "disabled"
        return false, "disabled"
    end
    if self.state ~= "idle" and self.state ~= "ended" then
        return false, "already-started"
    end
    local now = self.now()
    -- A genuine fight resuming inside the saved quiet window adopts the SAVED
    -- lock (day/stage/n/growth) instead of rerolling a fresh participant count.
    if self.resume_pending and self.lock ~= nil and now <= (self.resume_until or 0) then
        return M.resume(self, participants, world, now)
    end
    -- A real quiet elapsed (or no durable lock): drop any stale resume and let a
    -- fresh 5s confirmation happen.
    self.resume_pending = false
    self.resume_until = 0
    -- reset per-encounter state (safe on first begin; required on re-arm)
    self.state = "confirming"
    self.participants = {}
    self.targets = {}
    self.order = {}
    self.counted_ids = {}
    self.late_pending = {}
    self.late_order = {}
    self.n_participants = 0
    self.lock = nil
    self.chain_len = 0
    self.last_skill_id = nil
    self.ended_reason = nil
    self.confirm_until = now + M.CONFIRM_WINDOW
    self.last_participant_time = now
    self.world = world
    -- Do not distance-filter early events against a stale previous-fight body
    -- snapshot; the next update supplies the current boss position.
    self._boss_state = nil
    if type(participants) == "table" then
        for i = 1, #participants do
            M.note_participant(self, participants[i], now)
        end
    end
    return true
end

--- Resume a saved fight inside the remaining quiet window. The LOCK (day/stage/
--- n/growth) is preserved verbatim; only the live participant/target set is
--- re-seeded from the arriving entity. n is NEVER rescanned or rescaled.
function M.resume(self, participants, world, now)
    now = now or self.now()
    if self.lock == nil then
        return false, "no-lock"
    end
    self.resume_pending = false
    self.resume_until = 0
    self.ended_reason = nil
    self.participants = {}
    self.targets = {}
    self.order = {}
    self.late_pending = {}
    self.late_order = {}
    self.world = world or self.world
    -- The counted set is durable fight state: a loaded/saved fight keeps the
    -- identities it already counted, and the arriving players are re-marked so a
    -- later departure/return cannot strengthen the lock again.
    if self.counted_ids == nil then
        self.counted_ids = {}
    end
    if type(participants) == "table" then
        for i = 1, #participants do
            local e = participants[i]
            if e ~= nil then
                M.restore_participant(self, e)
                M.mark_counted(self, e)
            end
        end
    end
    -- Preserve the confirmed participant count: the lock drives all scaling.
    local locked_n = tonumber(self.lock.n)
    self.n_participants = locked_n ~= nil and math.max(0, math.floor(locked_n)) or #self.order
    self.last_participant_time = now
    self.state = "active"
    return true, "resumed"
end

--- Register/refresh a genuine player participant.
-- During confirmation this adds to the locked count (capped). After the lock a
-- late arrival is STILL recorded as a damage target; for B01 it additionally
-- becomes a PENDING participant that may raise the lock once it has stayed real
-- for `B01_LATE_JOIN_STABLE` seconds. Every other boss keeps the old behaviour
-- (acknowledged target, never rescales health).
function M.note_participant(self, entity, now)
    if entity == nil then
        return false
    end
    now = now or self.now()
    if self.b01 then
        local ok, why = M.valid_participant(self, entity)
        if not ok then
            return false, why
        end
    end
    self.last_participant_time = now
    self.targets[entity] = true
    if self.state == "confirming" then
        -- A player counted earlier in this fight (left and came back before the
        -- lock) restores participation without consuming the cap or counting twice.
        local counted = M.is_counted(self, entity)
        if not counted and self.n_participants >= M.participant_cap(self) then
            return false, "cap"
        end
        if not self.participants[entity] then
            M.restore_participant(self, entity)
            if not counted then
                M.mark_counted(self, entity)
                self.n_participants = self.n_participants + 1
            end
        end
        return true
    end
    if self.b01 then
        return M.note_late_join(self, entity, now)
    end
    -- after lock, a late arrival is acknowledged but NEVER rescales the fight
    return false, "locked"
end

--- B01 late arrival. The first genuine post-lock event arms a pending timer.
-- Repeated events do NOT restart it (otherwise a fighting joiner never counts).
-- The lock is raised only by `tick_late_join`; a departure never lowers it.
function M.note_late_join(self, entity, now)
    if self.lock == nil then
        return false, "no-lock"
    end
    if self.participants[entity] then
        return true, "confirmed"
    end
    -- A returning already-counted player: restore participation/eligibility only.
    -- They are part of the locked count already, so this never raises the lock.
    if M.is_counted(self, entity) then
        M.restore_participant(self, entity)
        return true, "returned"
    end
    local cap = M.participant_cap(self)
    if (tonumber(self.lock.n) or 0) >= cap then
        return false, "cap"
    end
    if self.late_pending[entity] == nil then
        self.late_pending[entity] = now
        table.insert(self.late_order, entity)
    end
    return true, "pending"
end

--- Promote stable B01 late arrivals. Runs on the encounter tick (0.5s), so the
-- lock rises at most once per arrival after the 5s buffer, never above six.
-- `lock.n` is monotonic for the lifetime of the lock: leaving players do not
-- lower it, and an already-released damage budget is never re-applied.
function M.tick_late_join(self, now)
    if not self.b01 or self.state ~= "active" or self.lock == nil then
        return 0
    end
    local cap = M.participant_cap(self)
    local keep = {}
    local promoted = 0
    for i = 1, #self.late_order do
        local entity = self.late_order[i]
        local since = entity ~= nil and self.late_pending[entity] or nil
        if since ~= nil then
            local ok = M.valid_participant(self, entity)
            if not ok then
                self.late_pending[entity] = nil
            elseif (tonumber(self.lock.n) or 0) >= cap then
                -- At the cap the target stays eligible for damage but the lock
                -- must not grow; drop the pending entry instead of idling it.
                self.late_pending[entity] = nil
            elseif now - since >= M.B01_LATE_JOIN_STABLE - M.EPS then
                self.lock.n = math.max(0, math.floor(tonumber(self.lock.n) or 0)) + 1
                M.restore_participant(self, entity)
                M.mark_counted(self, entity)
                if self.n_participants < self.lock.n then
                    self.n_participants = self.lock.n
                end
                self.late_pending[entity] = nil
                promoted = promoted + 1
            else
                table.insert(keep, entity)
            end
        end
    end
    self.late_order = keep
    return promoted
end

--- Refresh ongoing combat activity without adding a participant. Keeps a
-- sustained fight (same target, no new events) from being declared quiet.
function M.note_activity(self, now)
    now = now or self.now()
    self.last_participant_time = now
    return true
end

--- Remove a participant. Post-lock this is a no-op for scaling/S; a B01
-- departure also never lowers the confirmed lock (only the live count).
function M.drop_participant(self, entity)
    if self.late_pending[entity] ~= nil then
        self.late_pending[entity] = nil
        self.targets[entity] = nil
        return true
    end
    if self.participants[entity] == nil then
        return false
    end
    self.participants[entity] = nil
    self.targets[entity] = nil
    self.n_participants = math.max(0, self.n_participants - 1)
    return true
end

--- Lock the encounter snapshot once the confirmation window elapses. The
--- snapshot carries day, ADOPTED growth and stage alongside n, so boss health /
--- damage read a frozen growth while the fight is active; a world phase
--- boundary must NOT update an existing fight.
function M.confirm(self, now)
    now = now or self.now()
    if self.state ~= "confirming" then
        return false, "not-confirming"
    end
    -- A cave without a canonical summary keeps confirming. A saved lock is restored separately.
    if
        self.world ~= nil
        and type(self.world.can_start_event) == "function"
        and self.world:can_start_event() == false
    then
        return false, "world-unknown"
    end
    local day = 1
    local stage = 1
    local growth = 0
    if self.world ~= nil and type(self.world.world_day) == "number" and self.world.world_day >= 1 then
        day = self.world.world_day
    end
    if self.world ~= nil and type(self.world.mechanics_stage) == "function" then
        local s = self.world:mechanics_stage()
        if type(s) == "number" and s == s then
            stage = math.max(1, math.floor(s))
        end
    end
    -- The ACTUAL adopted growth from the world (nil world_growth -> 0). A world
    -- without a growth() method contributes 0 rather than erroring.
    if self.world ~= nil and type(self.world.growth) == "function" then
        local g = self.world:growth()
        if type(g) == "number" and g == g then
            growth = math.max(0, math.min(1, g))
        end
    end
    -- B01: a candidate admitted during the opening window is re-checked at lock
    -- time against its CURRENT body. Walking out, dying or becoming a ghost
    -- after the event was received must not enter the base tier. Their counted
    -- identity is released too, so a genuine return is a normal late join.
    if self.b01 then
        local keep = {}
        for i = 1, #self.order do
            local ent = self.order[i]
            if self.participants[ent] then
                local ok = M.valid_participant(self, ent)
                if ok then
                    keep[#keep + 1] = ent
                else
                    self.participants[ent] = nil
                    self.targets[ent] = nil
                    local id = participant_identity(ent)
                    if id ~= nil and self.counted_ids ~= nil then
                        self.counted_ids[id] = nil
                    end
                    if self.n_participants > 0 then
                        self.n_participants = self.n_participants - 1
                    end
                end
            end
        end
        self.order = keep
    end
    self.lock = { day = day, stage = stage, n = self.n_participants, growth = growth, ts = now }
    self.state = "active"
    return true
end

function M.update(self, now, boss_state)
    self._boss_state = boss_state
    if self.state == "ended" then
        return "ended"
    end
    if not M.tracking_enabled(self) then
        self.state = "ended"
        self.ended_reason = "disabled"
        return "disabled"
    end
    -- A loaded encounter sits "idle" until a genuine activity arrives. If the
    -- remaining quiet window elapses with no player, drop the stale resume so the
    -- next fight starts a FRESH 5s confirmation.
    if self.state == "idle" then
        if self.resume_pending and now > (self.resume_until or 0) then
            self.resume_pending = false
            self.lock = nil
            return "resume-expired"
        end
        return "idle"
    end
    if self.state == "confirming" and now >= self.confirm_until then
        M.confirm(self, now)
    end
    if self.state ~= "active" then
        return "confirming"
    end

    -- Stable late arrivals can raise the number used by the next health refresh.
    if self.b01 then
        M.tick_late_join(self, now)
    end

    -- quiet exit: no live participant activity for QUIET_EXIT seconds. The
    -- component refreshes last_participant_time while genuinely fighting, so a
    -- sustained fight is never cut short and a real lull still ends cleanly.
    -- This runs on REAL quiet regardless of whether Mod skills are enabled.
    if (now - self.last_participant_time) > M.QUIET_EXIT then
        M.cancel(self, "quiet")
        return "quiet-exit"
    end

    return "stats-only"
end

function M.cancel(self, reason)
    self.state = "ended"
    self.ended_reason = reason or "cancelled"
    -- A GENUINE 30s quiet ends the fight: the durable lock is dropped with it,
    -- so the next engagement performs a fresh 5s confirmation and adopts the
    -- current world growth instead of resuming a stale snapshot.
    if self.ended_reason == "quiet" then
        self.lock = nil
        self.resume_pending = false
        self.resume_until = 0
    end
    self.late_pending = {}
    self.late_order = {}
    return self.ended_reason
end

function M.on_death(self)
    return M.cancel(self, "death")
end
function M.on_remove(self)
    return M.cancel(self, "remove")
end

function M.suspend(self, now)
    now = now or self.now()
    if self.state == "idle" and self.resume_pending then
        -- already suspended: simply restart the relative window from NOW.
        self.resume_until = now + M.QUIET_EXIT
        return true, "waiting"
    end
    if self.state ~= "active" and self.state ~= "confirming" then
        return M.cancel(self, "sleep")
    end
    self.late_pending = {}
    self.late_order = {}
    self.resume_pending = self.lock ~= nil
    self.resume_until = now + M.QUIET_EXIT
    self.state = "idle"
    return true
end

function M.snapshot(self)
    local lock = self.lock
    return {
        state = self.state,
        day = lock and lock.day or nil,
        stage = lock and lock.stage or nil,
        n = lock and lock.n or self.n_participants,
        growth = lock and lock.growth or nil,
        chain_len = self.chain_len,
        last_skill_id = self.last_skill_id,
        cast_count = self.cast_count,
        reserved = false,
    }
end

--- Relative quiet time left at this instant (0..QUIET_EXIT). Persisting a
-- RELATIVE remainder (never an absolute GetTime deadline) is what lets a loaded
-- entity rebuild the resume window from the new clock.
function M.quiet_remaining(self, now)
    now = now or self.now()
    if self.resume_pending then
        local left = (self.resume_until or 0) - now
        if left < 0 then
            left = 0
        elseif left > M.QUIET_EXIT then
            left = M.QUIET_EXIT
        end
        return left
    end
    if self.state ~= "active" and self.state ~= "confirming" then
        return 0
    end
    local left = M.QUIET_EXIT - (now - (self.last_participant_time or now))
    if left < 0 then
        left = 0
    elseif left > M.QUIET_EXIT then
        left = M.QUIET_EXIT
    end
    return left
end

--- Persist only durable encounter facts. In-flight casts/zones/shields/support
-- leases are NOT saved; on load the encounter returns to a safe combat-ready
-- state (they are cancelled, never replayed).
function M.serialize(self)
    local now = self.now()
    local lock = nil
    if self.lock ~= nil and (self.state == "active" or self.state == "confirming" or self.resume_pending) then
        -- copy: the save must not alias live mutable lock state
        lock = {
            day = self.lock.day,
            stage = self.lock.stage,
            n = self.lock.n,
            growth = self.lock.growth,
            ts = self.lock.ts,
        }
    end
    -- Only stable, serializable identities (userid / GUID) are persisted; a bare
    -- instance token is process-local bookkeeping and never enters a save.
    local counted = nil
    if self.counted_ids ~= nil then
        local list = {}
        for id in pairs(self.counted_ids) do
            if serializable_identity(id) then
                list[#list + 1] = id
            end
        end
        if #list > 0 then
            table.sort(list)
            counted = list
        end
    end
    return {
        version = C.SAVE_VERSION,
        state = self.state == "ended" and "idle" or self.state,
        lock = lock,
        -- The live count is advisory; a restored lock.n is authoritative and is
        -- never lowered by a load. Both are written so a future inspection can
        -- distinguish a confirmed count from the current live set.
        n_participants = self.n_participants,
        counted_ids = counted,
        quiet_remaining = M.quiet_remaining(self, now),
        chain_len = self.chain_len,
        last_skill_id = self.last_skill_id,
        cast_count = self.cast_count,
    }
end

function M.deserialize(self, data)
    if type(data) ~= "table" then
        return false, "no-data"
    end
    if data.version ~= C.SAVE_VERSION then
        return false, "version"
    end
    if data.content_version ~= nil then
        return false, "content-version"
    end
    local lock = data.lock
    if type(lock) == "table" then
        local n = tonumber(lock.n) or 0
        self.lock = {
            day = tonumber(lock.day) or 1,
            stage = tonumber(lock.stage) or 1,
            n = math.max(0, math.floor(n)),
            growth = tonumber(lock.growth) or 0,
            ts = tonumber(lock.ts),
        }
    else
        self.lock = nil
    end
    self.chain_len = math.max(0, math.floor(tonumber(data.chain_len) or 0))
    self.last_skill_id = data.last_skill_id
    self.cast_count = tonumber(data.cast_count) or 0
    self.participants = {}
    self.targets = {}
    self.order = {}
    -- Counted identities are durable fight state; a save without the field (or
    -- with an un-serializable row) simply restores an empty set.
    self.counted_ids = {}
    if type(data.counted_ids) == "table" then
        for i = 1, #data.counted_ids do
            local id = data.counted_ids[i]
            if serializable_identity(id) then
                self.counted_ids[id] = true
            end
        end
    end
    self.late_pending = {}
    self.late_order = {}
    self.state = "idle"
    self.ended_reason = nil
    -- A restored lock.n is the confirmed count and is never lowered here.
    self.n_participants = self.lock ~= nil and self.lock.n
        or math.max(0, math.floor(tonumber(data.n_participants) or 0))
    self.last_participant_time = self.now()
    -- Resume window is rebuilt from THIS clock; a save made 10s into the quiet
    -- window has 20s left, independent of the old process' GetTime origin.
    local left = tonumber(data.quiet_remaining) or 0
    if left < 0 then
        left = 0
    elseif left > M.QUIET_EXIT then
        left = M.QUIET_EXIT
    end
    if self.lock ~= nil and left > 0 then
        self.resume_pending = true
        self.resume_until = self.last_participant_time + left
    else
        self.resume_pending = false
        self.resume_until = 0
    end
    return true
end

return M
