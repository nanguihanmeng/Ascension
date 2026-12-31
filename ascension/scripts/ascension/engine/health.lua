-- Keep the existing health API for Boss, player and ordinary creature callers.
local contribution = require("ascension.engine.health_contribution")
local resize = require("ascension.engine.health_resize")
local M = {}

M.EPS = contribution.epsilon
M.is_dead = resize.is_dead
M.target_max = resize.target_max
M.preserve = resize.preserve
M.capture_base = resize.capture_base
M.apply_fraction_preserving = resize.apply_fraction_preserving
M.restore_fraction = resize.restore_fraction
M.new_contribution = contribution.new_contribution
M.apply_contribution = contribution.apply_contribution
M.detach = contribution.detach
M.serialize = contribution.serialize
M.deserialize = contribution.deserialize

--------------------------------------------------------------------------
-- Source-keyed absorb shield (temporary, can end early)
--------------------------------------------------------------------------

--- A shield that lives under OUR key only, so releasing it removes exactly its
-- own modifier and never another source's absorption. `health` may expose an
-- official `externalabsorbmodifiers` list with SetModifier/RemoveModifier.
function M.new_shield(key)
    return {
        key = key,
        fraction = 0, -- absorb fraction [0,1)
        remaining = 0, -- depletable shield HP (0 = pure fraction shield)
        window = 0, -- seconds, 0 = no timed end
        active = false,
        end_at = nil,
    }
end

--- Arm the shield. `fraction` is the absorb fraction; `hp` an optional
-- depletable pool; `window` an optional timer.
function M.arm_shield(shield, health, fraction, hp, window, now)
    if shield == nil or health == nil then
        return false, "no-shield"
    end
    shield.fraction = math.max(0, math.min(0.95, tonumber(fraction) or 0))
    shield.remaining = math.max(0, tonumber(hp) or 0)
    shield.window = math.max(0, tonumber(window) or 0)
    shield.active = true
    shield.end_at = (shield.window > 0) and ((now or 0) + shield.window) or nil
    local list = health.externalabsorbmodifiers
    if list ~= nil and list.SetModifier ~= nil then
        list:SetModifier(shield.key, shield.fraction)
    end
    return true
end

--- Reduce the shield by incoming pre-absorb damage. Returns (absorbed, expired).
function M.shield_on_damage(shield, damage)
    if shield == nil or not shield.active then
        return 0, true
    end
    damage = math.max(0, tonumber(damage) or 0)
    if shield.fraction <= 0 then
        return 0, false
    end
    local absorbed = damage * shield.fraction
    if shield.remaining > 0 then
        absorbed = math.min(absorbed, shield.remaining)
        shield.remaining = shield.remaining - absorbed
        if shield.remaining <= 0 then
            shield.active = false
            return absorbed, true
        end
    end
    return absorbed, false
end

--- Returns true when the shield should end (window elapsed or depleted).
function M.shield_expired(shield, now)
    if shield == nil or not shield.active then
        return true
    end
    if shield.remaining <= 0 and shield.fraction > 0 and shield.window == 0 then
        -- pure-fraction shield with no pool never self-expires
        return false
    end
    if shield.end_at ~= nil and (now or 0) >= shield.end_at then
        return true
    end
    return false
end

--- Release ONLY our key.
function M.release_shield(shield, health)
    if shield == nil then
        return false
    end
    local was_active = shield.active
    shield.active = false
    shield.fraction = 0
    shield.remaining = 0
    shield.end_at = nil
    if health ~= nil then
        local list = health.externalabsorbmodifiers
        if list ~= nil and list.RemoveModifier ~= nil then
            list:RemoveModifier(shield.key)
        end
    end
    return was_active
end

return M
