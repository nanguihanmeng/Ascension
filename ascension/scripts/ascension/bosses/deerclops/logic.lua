-- deer_proto.logic
--
-- Nonvisual bookkeeping for the deerclops "split ice" prototype.
--
-- This module owns no timer, engine call, animation, StateGraph, prefab or
-- effect. Every time value is supplied by the caller. It only records the
-- chosen branch, released hazards and per-target damage budgets.

local Logic = {}
Logic.__index = Logic

local EPS = 1e-9
local DEG = math.pi / 180
local OPENING_CAP = 0.8
local CHASE_CAP = 0.9
local SPLIT_CAP = 1.1
local ROUND_CAP = 1.9
local COOLDOWN = 8

-- Hard takeovers that clear the whole round. Any other reason only stops the
-- body and leaves already-released danger to settle.
local TERMINAL = {
    death = true,
    remove = true,
    disable = true,
    ["end"] = true,
}

local function deep_copy(value, seen)
    if type(value) ~= "table" then
        return value
    end
    seen = seen or {}
    local copied = seen[value]
    if copied then
        return copied
    end
    copied = {}
    seen[value] = copied
    for key, item in pairs(value) do
        copied[deep_copy(key, seen)] = deep_copy(item, seen)
    end
    return copied
end

local function point(value)
    if type(value) ~= "table" then
        return nil
    end
    if type(value.x) ~= "number" or type(value.z) ~= "number" then
        return nil
    end
    return value.x, value.z
end

local function normalize(dx, dz)
    if type(dx) ~= "number" or type(dz) ~= "number" then
        return nil
    end
    local length = math.sqrt(dx * dx + dz * dz)
    if length <= EPS then
        return nil
    end
    return dx / length, dz / length
end

local function unit_between(ox, oz, tx, tz)
    return normalize(tx - ox, tz - oz)
end

local function clear_array(items)
    for index = #items, 1, -1 do
        items[index] = nil
    end
end

local function replace_array(target, source)
    clear_array(target)
    for index = 1, #source do
        target[index] = source[index]
    end
end

function Logic.new()
    local self = setmetatable({}, Logic)
    self.state = "idle"
    self.aim = { dx = 1, dz = 0 }
    self.branch = nil
    self.branch_side = nil
    self.pending = {}
    self.seq = 0
    self.next_at = 0
    self.until_ts = 0

    self._origin = nil
    self._locked = false
    self._queue_n = 0
    self._hazards = {}
    self._hit = { opening = {}, follow = {} }
    self._credit = { opening = {}, follow = {} }
    self._round = {}
    return self
end

function Logic:begin(now, origin, target)
    if self.state ~= "idle" then
        return false
    end
    if type(now) ~= "number" then
        return false
    end
    if now < (self.next_at or 0) then
        return false
    end
    if #self.pending > 0 then
        return false
    end

    local ox, oz = point(origin)
    if not ox then
        return false
    end

    -- Advancing the round sequence retires every id from the previous round.
    self.seq = self.seq + 1
    self._queue_n = 0
    self._hazards = {}
    self._hit = { opening = {}, follow = {} }
    self._credit = { opening = {}, follow = {} }
    self._round = {}
    clear_array(self.pending)

    self._origin = { x = ox, z = oz }
    self.aim = { dx = 1, dz = 0 }
    local tx, tz = point(target)
    if tx then
        local dx, dz = unit_between(ox, oz, tx, tz)
        if dx then
            self.aim = { dx = dx, dz = dz }
        end
    end

    self.state = "opening"
    self.branch = nil
    self.branch_side = nil
    self._locked = false
    self.until_ts = 0
    return true
end

function Logic:lock(target)
    if self._locked then
        return { dx = self.aim.dx, dz = self.aim.dz }
    end
    if self.state ~= "opening" or not self._origin then
        return nil
    end

    local tx, tz = point(target)
    if tx then
        local dx, dz = unit_between(self._origin.x, self._origin.z, tx, tz)
        if dx then
            self.aim = { dx = dx, dz = dz }
        end
    end
    self._locked = true
    return { dx = self.aim.dx, dz = self.aim.dz }
end

function Logic:choose(target)
    if self.branch then
        return self.branch
    end
    if self.state ~= "opening" or not self._origin then
        return nil
    end
    -- A decision also freezes the direction when lock() was not called.
    self._locked = true

    local tx, tz = point(target)
    if not tx then
        self.branch = "recovery"
        self.branch_side = 1
        return self.branch
    end

    local ox, oz = self._origin.x, self._origin.z
    local px, pz = tx - ox, tz - oz
    local distance = math.sqrt(px * px + pz * pz)

    -- Lateral sign against the locked aim; +1 keeps the left-hand flank.
    -- It is fixed on the first decision and never repicked.
    local lateral = px * -self.aim.dz + pz * self.aim.dx
    self.branch_side = lateral >= 0 and 1 or -1

    if distance > 14 + EPS then
        self.branch = "recovery"
        return self.branch
    end

    local forward = px * self.aim.dx + pz * self.aim.dz
    local width = math.abs(px * self.aim.dz - pz * self.aim.dx)
    if distance <= 11 + EPS and forward >= -EPS and width <= 1.4 + EPS then
        self.branch = "chase"
    else
        self.branch = "split"
    end
    return self.branch
end

function Logic:phase(name)
    if name == "chase" then
        if self.state ~= "opening" or self.branch ~= "chase" then
            return false
        end
        self.state = "chase"
        return true
    end

    if name == "split" then
        if self.state ~= "opening" or self.branch ~= "split" then
            return false
        end
        self.state = "split"
        return true
    end

    if name == "recovery" then
        if self.state == "opening" then
            if self.branch ~= "recovery" then
                return false
            end
        elseif self.state ~= "chase" and self.state ~= "split" then
            return false
        end
        self.state = "recovery"
        return true
    end

    if name == "idle" then
        if self.state == "recovery" then
            self.state = "idle"
            return true
        end
        return false
    end

    return false
end

-- Nonvisual target-loss transition. Released hazards retain their budgets.

function Logic:lose_target()
    if self.state == "opening" then
        self.state = "recovery"
        self.branch = "recovery"
        return true
    end

    if self.state == "chase" or self.state == "split" then
        self.state = "recovery"
        return true
    end

    return false
end

function Logic:queue(geometry, phase, now, delay, mult)
    if type(geometry) ~= "table" then
        return nil
    end
    if phase ~= "opening" and phase ~= "follow" then
        return nil
    end
    if type(now) ~= "number" or type(delay) ~= "number" or delay < 0 then
        return nil
    end
    if type(mult) ~= "number" or mult < 0 then
        return nil
    end

    if phase == "opening" then
        if self.state ~= "opening" then
            return nil
        end
    else
        if self.state ~= "chase" and self.state ~= "split" then
            return nil
        end
        if self.branch ~= "chase" and self.branch ~= "split" then
            return nil
        end
    end

    self._queue_n = self._queue_n + 1
    local id = tostring(self.seq) .. ":" .. tostring(self._queue_n)
    local hazard = {
        id = id,
        seq = self.seq,
        phase = phase,
        due = now + delay,
        mult = mult,
        geometry = deep_copy(geometry),
        valid = true,
    }
    self._hazards[id] = hazard
    self.pending[#self.pending + 1] = hazard
    return hazard
end

function Logic:ready(now)
    if type(now) ~= "number" then
        return {}
    end

    local released = {}
    local waiting = {}
    for index = 1, #self.pending do
        local hazard = self.pending[index]
        if hazard.due <= now + EPS then
            released[#released + 1] = hazard
        else
            waiting[#waiting + 1] = hazard
        end
    end
    replace_array(self.pending, waiting)

    table.sort(released, function(left, right)
        if left.due ~= right.due then
            return left.due < right.due
        end
        return left.id < right.id
    end)
    return released
end

function Logic:damage(hazard, target_key)
    if type(hazard) ~= "table" or hazard.id == nil or target_key == nil then
        return 0
    end

    local entry = self._hazards[hazard.id]
    if not entry or not entry.valid or entry.seq ~= self.seq then
        return 0
    end

    local phase = entry.phase
    if phase ~= "opening" and phase ~= "follow" then
        return 0
    end
    if self._hit[phase][target_key] then
        return 0
    end

    local cap
    if phase == "opening" then
        cap = OPENING_CAP
    elseif self.branch == "chase" then
        cap = CHASE_CAP
    elseif self.branch == "split" then
        cap = SPLIT_CAP
    else
        return 0
    end

    local used_phase = self._credit[phase][target_key] or 0
    local used_round = self._round[target_key] or 0
    local remaining = cap - used_phase
    local round_remaining = ROUND_CAP - used_round
    if round_remaining < remaining then
        remaining = round_remaining
    end

    local allowed = entry.mult
    if allowed > remaining then
        allowed = remaining
    end
    if allowed <= 0 then
        return 0
    end

    self._hit[phase][target_key] = true
    self._credit[phase][target_key] = used_phase + allowed
    self._round[target_key] = used_round + allowed
    return allowed
end

function Logic:interrupt(reason)
    self.state = "idle"
    if TERMINAL[reason] then
        for _, hazard in pairs(self._hazards) do
            hazard.valid = false
        end
        self._hazards = {}
        clear_array(self.pending)
    end
    return true
end

function Logic:finish(now)
    if type(now) ~= "number" then
        return false
    end
    self.state = "idle"
    self.next_at = now + COOLDOWN
    self.until_ts = 0
    return true
end

local contains

local function contains_corridor(geometry, x, z)
    if type(geometry.x) ~= "number" or type(geometry.z) ~= "number" then
        return false
    end
    if type(geometry.length) ~= "number" or geometry.length < 0 then
        return false
    end
    if type(geometry.halfwidth) ~= "number" or geometry.halfwidth < 0 then
        return false
    end

    local dx, dz = normalize(geometry.dx, geometry.dz)
    if not dx then
        return false
    end

    local px, pz = x - geometry.x, z - geometry.z
    local forward = px * dx + pz * dz
    local lateral = math.abs(px * dz - pz * dx)
    return forward >= -EPS and forward <= geometry.length + EPS and lateral <= geometry.halfwidth + EPS
end

local function contains_circle(geometry, x, z)
    if type(geometry.x) ~= "number" or type(geometry.z) ~= "number" then
        return false
    end
    if type(geometry.radius) ~= "number" or geometry.radius < 0 then
        return false
    end
    local dx, dz = x - geometry.x, z - geometry.z
    return dx * dx + dz * dz <= geometry.radius * geometry.radius + 1e-9
end

local function contains_lanes(geometry, x, z)
    if type(geometry.lanes) ~= "table" then
        return false
    end
    for index = 1, #geometry.lanes do
        if contains(geometry.lanes[index], x, z) then
            return true
        end
    end
    return false
end

-- A sector is an annular wedge around a normalized direction. The outer rim
-- and both angular edges are inclusive; the inner disc is not part of it, so
-- closing on the boss stays outside its own flanking band.
local function contains_sector(geometry, x, z)
    if type(geometry.x) ~= "number" or type(geometry.z) ~= "number" then
        return false
    end
    if type(geometry.inner) ~= "number" or geometry.inner < 0 then
        return false
    end
    if type(geometry.outer) ~= "number" or geometry.outer < geometry.inner then
        return false
    end
    if type(geometry.halfangle) ~= "number" or geometry.halfangle < 0 or geometry.halfangle > 180 then
        return false
    end

    local dx, dz = normalize(geometry.dx, geometry.dz)
    if not dx then
        return false
    end

    local px, pz = x - geometry.x, z - geometry.z
    local radius = math.sqrt(px * px + pz * pz)
    if radius < geometry.inner - EPS or radius > geometry.outer + EPS then
        return false
    end
    if radius <= EPS then
        return false
    end

    local cosine = (px * dx + pz * dz) / radius
    return cosine >= math.cos(geometry.halfangle * DEG) - EPS
end

contains = function(geometry, x, z)
    if type(geometry) ~= "table" then
        return false
    end
    if type(x) ~= "number" or type(z) ~= "number" then
        return false
    end
    if geometry.kind == "corridor" then
        return contains_corridor(geometry, x, z)
    end
    if geometry.kind == "circle" then
        return contains_circle(geometry, x, z)
    end
    if geometry.kind == "sector" then
        return contains_sector(geometry, x, z)
    end
    if geometry.kind == "lanes" then
        return contains_lanes(geometry, x, z)
    end
    return false
end

Logic.contains = contains

return Logic
