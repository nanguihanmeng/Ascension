-- Module: ascension.engine.health_contribution
-- Responsibility: Track health ownership and keep the saved fraction until it is applied.
-- Context: server
-- Exports: apply_contribution, deserialize, detach, epsilon, new_contribution, serialize
-- Owns: contribution base, applied maximum and deferred save fraction.

local resize = require("ascension.engine.health_resize")
local M = {}
M.epsilon = 1e-9

function M.new_contribution()
    return { mult = 1, active = false, restored = false }
end

local function close(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) <= M.epsilon
end

local function select_base(contrib, reported, supplied, authoritative)
    if authoritative then
        return supplied
    end
    if close(reported, contrib.applied_max) or reported == nil then
        return contrib.base_max or supplied or reported
    end
    -- No active write accounts for the live maximum. The native value is the base.
    return reported
end

local function apply_resize(contrib, health, replica, target)
    if contrib.saved_fraction ~= nil then
        return resize.restore_fraction(health, replica, target, contrib.saved_fraction)
    end
    if close(target, health.maxhealth) then
        return false, "unchanged"
    end
    return resize.apply_fraction_preserving(health, replica, target)
end

local function remember(contrib, base, target, mult)
    contrib.base_max, contrib.applied_max = base, target
    contrib.mult = type(mult) == "number" and mult or 1
    contrib.active = true
    if contrib.saved_fraction ~= nil then
        contrib.restored, contrib.saved_fraction = true, nil
    end
end

--- A failed write leaves ownership and any saved fraction available for retry.
function M.apply_contribution(contrib, health, replica, base_max, mult, authoritative_base)
    if contrib == nil then
        return false, "no-contrib"
    end
    if health == nil then
        return false, "no-health"
    end
    if resize.is_dead(health) then
        return false, "dead"
    end
    local base = select_base(contrib, health.maxhealth, base_max, authoritative_base)
    if base == nil then
        return false, "no-base"
    end
    local target = resize.target_max(base, mult)
    if target == nil then
        return false, "bad-target"
    end
    local changed, info = apply_resize(contrib, health, replica, target)
    if not changed and info ~= "unchanged" then
        return false, info
    end
    remember(contrib, base, target, mult)
    return changed, info
end

local function clear(contrib)
    contrib.base_max, contrib.applied_max, contrib.saved_fraction = nil, nil, nil
    contrib.active, contrib.mult = false, 1
end

--- Only a maximum that still contains this contribution may be reverted.
function M.detach(contrib, health, replica)
    if contrib == nil or contrib.base_max == nil then
        return false, "no-base"
    end
    if contrib.applied_max == nil then
        clear(contrib)
        return false, "inactive"
    end
    if health == nil then
        return false, "no-health"
    end
    if resize.is_dead(health) then
        return false, "dead"
    end
    if not close(health.maxhealth, contrib.applied_max) then
        clear(contrib)
        return false, "superseded"
    end
    if close(health.maxhealth, contrib.base_max) then
        clear(contrib)
        return false, "unchanged"
    end
    local ok, info = resize.apply_fraction_preserving(health, replica, contrib.base_max)
    if ok then
        clear(contrib)
    end
    return ok, info
end

local function save_fraction(contrib, health)
    if contrib.saved_fraction ~= nil then
        return contrib.saved_fraction
    end
    if health ~= nil and type(health.maxhealth) == "number" and health.maxhealth > 0 then
        return math.max(0, math.min(1, (health.currenthealth or health.maxhealth) / health.maxhealth))
    end
end

function M.serialize(contrib, health)
    if contrib == nil then
        return nil
    end
    return {
        base_max = contrib.base_max,
        mult = contrib.mult,
        applied_max = contrib.applied_max,
        fraction = save_fraction(contrib, health),
    }
end

function M.deserialize(contrib, data)
    if contrib == nil or type(data) ~= "table" then
        return false
    end
    contrib.base_max = tonumber(data.base_max)
    contrib.mult = tonumber(data.mult) or 1
    contrib.applied_max = tonumber(data.applied_max)
    contrib.active = contrib.applied_max ~= nil
    contrib.saved_fraction = tonumber(data.fraction)
    contrib.restored = false
    return true
end

return M
