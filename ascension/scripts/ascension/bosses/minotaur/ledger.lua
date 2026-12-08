-- Pure identifier bookkeeping for the M3 place-stone to M1 charge link.
-- No engine calls, no globals, no position/angle/animation/effect/speed/timing data.
-- Callers must supply real evidence that the target is valid at every release gate.

local M = {}

local api = {}
api.__index = api

local function snapshot(active)
    return {
        seq = active.seq,
        target = active.target,
        phase = active.phase,
        stone = active.stone,
        landed = active.landed,
        destroyed = active.destroyed,
    }
end

local function match_seq(active, seq)
    if active == nil then
        return false, "no_active"
    end
    if seq == nil or seq == false then
        return false, "missing_seq"
    end
    if seq ~= active.seq then
        return false, "stale_seq"
    end
    return true, "ok"
end

local function match_stone(active, stone)
    if stone == nil or stone == false then
        return false, "missing_stone"
    end
    if active.stone == nil then
        return false, "stone_not_registered"
    end
    if stone ~= active.stone then
        return false, "stone_mismatch"
    end
    return true, "ok"
end

local function connect_gate(active, seq, stone, target_valid)
    local ok, reason = match_seq(active, seq)
    if not ok then
        return false, reason
    end
    if active.phase == "placing" then
        return false, "not_landed"
    end
    if active.phase ~= "landed" then
        return false, "invalid_phase"
    end
    if active.destroyed then
        return false, "destroyed"
    end
    ok, reason = match_stone(active, stone)
    if not ok then
        return false, reason
    end
    if target_valid ~= true then
        return false, "target_invalid"
    end
    return true, "ready"
end

function M.new()
    local self = setmetatable({}, api)
    self._seq = 0
    self._active = nil
    return self
end

function api:Begin(target)
    if self._active ~= nil then
        return nil, "busy"
    end
    if target == nil or target == false then
        return nil, "invalid_target"
    end
    self._seq = self._seq + 1
    self._active = {
        seq = self._seq,
        target = target,
        phase = "placing",
        stone = nil,
        landed = false,
        destroyed = false,
    }
    return self._seq
end

function api:Register(seq, stone)
    local active = self._active
    local ok, reason = match_seq(active, seq)
    if not ok then
        return false, reason
    end
    if active.phase ~= "placing" then
        return false, "not_placing"
    end
    if stone == nil or stone == false then
        return false, "invalid_stone"
    end
    if active.stone ~= nil then
        return false, "already_registered"
    end
    active.stone = stone
    return true, "registered"
end

function api:Land(seq, stone)
    local active = self._active
    local ok, reason = match_seq(active, seq)
    if not ok then
        return false, reason
    end
    if active.destroyed then
        return false, "destroyed"
    end
    if active.phase == "landed" then
        ok, reason = match_stone(active, stone)
        if not ok then
            return false, reason
        end
        return true, "already_landed"
    end
    if active.phase ~= "placing" then
        return false, "invalid_phase"
    end
    ok, reason = match_stone(active, stone)
    if not ok then
        return false, reason
    end
    active.landed = true
    active.phase = "landed"
    return true, "landed"
end

function api:CanConnect(seq, stone, target_valid)
    local ok, reason = connect_gate(self._active, seq, stone, target_valid)
    if not ok then
        return false, reason
    end
    return true, "ready"
end

function api:Commit(seq, stone, target_valid)
    local ok, reason = connect_gate(self._active, seq, stone, target_valid)
    if not ok then
        return false, reason
    end
    self._active.phase = "committed"
    return true, "committed"
end

function api:Destroy(seq, stone)
    local active = self._active
    local ok, reason = match_seq(active, seq)
    if not ok then
        return false, reason
    end
    ok, reason = match_stone(active, stone)
    if not ok then
        return false, reason
    end
    if active.destroyed then
        return true, "already_destroyed"
    end
    active.destroyed = true
    return true, "destroyed"
end

function api:Finish(seq, reason)
    local ok, why = match_seq(self._active, seq)
    if not ok then
        return false, why
    end
    self._active = nil
    if reason == nil then
        return true, "finished"
    end
    return true, reason
end

function api:Get(seq)
    local active = self._active
    if active == nil then
        return nil
    end
    if seq == nil or seq == false or seq ~= active.seq then
        return nil
    end
    return snapshot(active)
end

return M
