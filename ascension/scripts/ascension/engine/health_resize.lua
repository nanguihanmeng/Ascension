-- Module: ascension.engine.health_resize
-- Responsibility: Resize native health while preserving or restoring its saved fraction.
-- Context: server
-- Exports: apply_fraction_preserving, capture_base, is_dead, preserve, restore_fraction, target_max

local M = {}

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function M.is_dead(health)
    return health ~= nil and health.IsDead ~= nil and health:IsDead()
end

function M.target_max(base_max, multiplier)
    if not finite(base_max) or base_max <= 0 then
        return nil
    end
    local mult = type(multiplier) == "number" and multiplier or 1
    local target = base_max * mult
    if not finite(target) then
        return nil
    end
    return math.max(1, math.floor(target + 0.5))
end

function M.preserve(old_max, old_current, new_max)
    if not finite(old_max) or old_max <= 0 then
        return new_max, 1
    end
    local fraction = math.max(0, math.min(1, (old_current or old_max) / old_max))
    return math.min(new_max, math.floor(fraction * new_max + 0.5)), fraction
end

function M.capture_base(health)
    return health and health.maxhealth or nil
end

local function sync_replica(replica, maximum, current)
    if replica == nil then
        return
    end
    if replica.SetMax ~= nil then
        replica:SetMax(maximum)
    end
    if replica.SetCurrent ~= nil then
        replica:SetCurrent(current)
    end
    if replica.SetIsDead ~= nil then
        replica:SetIsDead(current <= 0)
    end
end

local function resize(health, replica, target, current, fraction)
    local old_max = health.maxhealth or target
    local old_cur = health.currenthealth or old_max
    health.maxhealth = target
    local ceiling = target
    if type(health.penalty) == "number" and health.penalty > 0 and type(health.GetMaxWithPenalty) == "function" then
        ceiling = math.max(0, math.min(target, health:GetMaxWithPenalty()))
    end
    local minimum = math.min(health.minhealth or 0, ceiling)
    current = math.max(minimum, math.min(current, ceiling))
    -- Native SetMaxHealth full-heals, so apply both values and sync the replica here.
    health.currenthealth = current
    sync_replica(replica, target, current)
    return { old_max = old_max, old_cur = old_cur, new_max = target, new_cur = current, fraction = fraction }
end

local function check(health, target)
    if health == nil then
        return "no-health"
    end
    if M.is_dead(health) then
        return "dead"
    end
    if target == nil then
        return "bad-target"
    end
end

function M.apply_fraction_preserving(health, replica, target)
    target = M.target_max(target, 1)
    local reason = check(health, target)
    if reason ~= nil then
        return false, reason
    end
    local current, fraction = M.preserve(health.maxhealth, health.currenthealth, target)
    return true, resize(health, replica, target, current, fraction)
end

function M.restore_fraction(health, replica, target, fraction)
    target = M.target_max(target, 1)
    local reason = check(health, target)
    if reason ~= nil then
        return false, reason
    end
    if not finite(fraction) then
        return false, "no-fraction"
    end
    fraction = math.max(0, math.min(1, fraction))
    local info = resize(health, replica, target, math.floor(fraction * target + 0.5), fraction)
    info.restored_from_save = true
    return true, info
end

return M
