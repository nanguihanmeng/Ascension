-- Ascension engine module: percentage-preserving health contribution.
-- Lua 5.1 compatible. No engine dependency: it operates on any object exposing
-- the official health-component shape (maxhealth / currenthealth / minhealth,
-- optional IsDead()) plus an optional replica with SetMax/SetCurrent/SetIsDead.
--
-- WHY (verified official contract): `components/health.lua::SetMaxHealth`
-- assigns `currenthealth = amount` as well as `maxhealth = amount`, i.e. it
-- FULL-HEALS. It also changes the HUD. Therefore the Mod must never call
-- SetMaxHealth to "scale" a live entity; it must compute the target max and
-- restore the previous FRACTION itself in the same frame.
--
-- Ownership rule: we track OUR base (the official max captured before we
-- touched anything) and OUR applied max. On load we restore both and never
-- re-apply scaling on top of an already-scaled max (no compounding).

local M = {}

M.EPS = 1e-9

local function is_dead(health)
    return health ~= nil and health.IsDead ~= nil and health:IsDead()
end
M.is_dead = is_dead

--- Target max for a base and multiplier. Rounded to a whole HP, min 1.
function M.target_max(base_max, multiplier)
    if type(base_max) ~= "number" or base_max <= 0 then
        return nil
    end
    local m = multiplier
    if type(m) ~= "number" then
        m = 1
    end
    local t = base_max * m
    if t < 1 then
        t = 1
    end
    return math.floor(t + 0.5)
end

--- Pure fraction preservation: given an old max/current pair and a new max,
-- return the rounded new current (clamped to [0, new_max]) and the fraction.
function M.preserve(old_max, old_cur, new_max)
    if type(old_max) ~= "number" or old_max <= 0 then
        return new_max, 1
    end
    local frac = (old_cur or old_max) / old_max
    if frac < 0 then
        frac = 0
    elseif frac > 1 then
        frac = 1
    end
    local cur = math.floor(frac * new_max + 0.5)
    if cur < 0 then
        cur = 0
    elseif cur > new_max then
        cur = new_max
    end
    return cur, frac
end

local function sync_replica(replica, max, cur)
    if replica == nil then
        return
    end
    if replica.SetMax ~= nil then
        replica:SetMax(max)
    end
    if replica.SetCurrent ~= nil then
        replica:SetCurrent(cur)
    end
    if replica.SetIsDead ~= nil then
        replica:SetIsDead(cur <= 0)
    end
end

--- Resize `health` to target_max while preserving its current fraction.
-- Returns (true, info) or (false, reason). Never revives a dead entity.
function M.apply_fraction_preserving(health, replica, target_max)
    if health == nil then
        return false, "no-health"
    end
    if is_dead(health) then
        return false, "dead"
    end
    target_max = M.target_max(target_max, 1)
    if target_max == nil then
        return false, "bad-target"
    end
    local old_max = health.maxhealth or target_max
    local old_cur = health.currenthealth or old_max
    local new_cur, frac = M.preserve(old_max, old_cur, target_max)
    local minh = health.minhealth or 0
    if minh > target_max then
        minh = target_max
    end
    if new_cur < minh then
        new_cur = minh
    end
    health.maxhealth = target_max
    health.currenthealth = new_cur
    sync_replica(replica, target_max, new_cur)
    return true, { old_max = old_max, old_cur = old_cur, new_max = target_max, new_cur = new_cur, fraction = frac }
end

--- Capture the official base max of an entity we are about to scale.
function M.capture_base(health)
    if health == nil then
        return nil
    end
    return health.maxhealth
end

--------------------------------------------------------------------------
-- Contribution object: our own bookkeeping, attached per entity.
--------------------------------------------------------------------------

function M.new_contribution()
    return {
        base_max = nil, -- official max captured before our first write
        mult = 1,
        applied_max = nil, -- what we last set (base_max * mult, rounded)
        active = false,
        -- Fraction captured at save time and consumed EXACTLY ONCE on load.
        -- The official health save persists current HP (not the scaled max), so
        -- the live fraction right after an official load is relative to the
        -- BASE max and would silently heal the boss if reused directly.
        saved_fraction = nil,
        restored = false,
    }
end

--- Restore a saved FRACTION onto a target max. Rounded, clamped to
-- [minhealth, target]. Never revives: a dead entity is refused and a 0
-- fraction stays 0. Returns (true, info) or (false, reason).
-- Exposed so the fresh-entity load path can be tested directly.
function M.restore_fraction(health, replica, target, fraction)
    if health == nil then
        return false, "no-health"
    end
    if is_dead(health) then
        return false, "dead"
    end
    target = M.target_max(target, 1)
    if target == nil then
        return false, "bad-target"
    end
    if type(fraction) ~= "number" then
        return false, "no-fraction"
    end
    local frac = fraction
    if frac < 0 then
        frac = 0
    elseif frac > 1 then
        frac = 1
    end
    local old_max = health.maxhealth
    local old_cur = health.currenthealth
    local minh = health.minhealth or 0
    if minh > target then
        minh = target
    end
    local cur = math.floor(frac * target + 0.5)
    if cur < minh then
        cur = minh
    end
    if cur > target then
        cur = target
    end
    health.maxhealth = target
    health.currenthealth = cur
    sync_replica(replica, target, cur)
    return true,
        {
            old_max = old_max,
            old_cur = old_cur,
            new_max = target,
            new_cur = cur,
            fraction = frac,
            restored_from_save = true,
        }
end

--- Apply/re-apply our contribution.
-- Returns (changed, info_or_reason). Idempotent for the same base+mult.
-- Respects official max changes: if the entity's reported max is neither what
-- we applied last nor absent, an official transformation/level-up changed the
-- base, so we adopt the new official max as our base instead of compounding.
function M.apply_contribution(contrib, health, replica, base_max, mult, authoritative_base)
    if contrib == nil then
        return false, "no-contrib"
    end
    if health == nil then
        return false, "no-health"
    end
    if is_dead(health) then
        return false, "dead"
    end
    local reported = health.maxhealth
    if authoritative_base then
        contrib.base_max = base_max
    elseif
        contrib.applied_max ~= nil
        and reported ~= contrib.applied_max
        and math.abs((reported or 0) - contrib.applied_max) > M.EPS
    then
        -- external/official change: adopt it as the new base
        contrib.base_max = reported
    end
    if contrib.base_max == nil then
        contrib.base_max = base_max or reported
    elseif base_max ~= nil and contrib.applied_max == nil then
        contrib.base_max = base_max
    end
    if contrib.base_max == nil then
        return false, "no-base"
    end
    local target = M.target_max(contrib.base_max, mult)
    if target == nil then
        return false, "bad-target"
    end
    contrib.mult = type(mult) == "number" and mult or 1

    -- Exactly-once restore from the fraction captured at save time. The official
    -- load has just reset the max to the BASE max and restored current HP, so
    -- the live fraction is wrong for a scaled boss; the saved fraction is the
    -- only correct source. Consumed once, then normal fraction-preserving
    -- updates resume.
    if contrib.saved_fraction ~= nil then
        local frac = contrib.saved_fraction
        contrib.saved_fraction = nil
        contrib.restored = true
        contrib.applied_max = target
        contrib.active = true
        local ok, info = M.restore_fraction(health, replica, target, frac)
        if ok then
            return true, info
        end
        return false, info
    end

    if contrib.applied_max == target and (not authoritative_base or reported == target) then
        return false, "unchanged"
    end
    local ok, info = M.apply_fraction_preserving(health, replica, target)
    if not ok then
        return false, info
    end
    contrib.applied_max = target
    contrib.active = true
    return true, info
end

--- Remove ONLY our contribution, restoring the official base (fraction kept).
-- If a THIRD PARTY changed the max after our last write, do NOT blindly
-- overwrite it with our stale base: drop our bookkeeping and leave their value
-- in place (our contribution is simply no longer represented).
function M.detach(contrib, health, replica)
    if contrib == nil or contrib.base_max == nil then
        return false, "no-base"
    end
    if health == nil then
        return false, "no-health"
    end
    if is_dead(health) then
        return false, "dead"
    end
    local reported = health.maxhealth
    if contrib.applied_max ~= nil and reported ~= nil and math.abs(reported - contrib.applied_max) > M.EPS then
        -- superseded by an external/official change: never clobber it
        contrib.applied_max = nil
        contrib.saved_fraction = nil
        contrib.active = false
        return false, "superseded"
    end
    local ok, info = M.apply_fraction_preserving(health, replica, contrib.base_max)
    if not ok then
        return false, info
    end
    contrib.applied_max = nil
    contrib.saved_fraction = nil
    contrib.active = false
    return true, info
end

--- Save payload. Persists our base/applied factor AND the current fraction so
-- the load path can restore the correct value even though the official health
-- save stores only the current HP against the (reset) base max.
function M.serialize(contrib, health)
    if contrib == nil then
        return nil
    end
    local frac = nil
    if health ~= nil and type(health.maxhealth) == "number" and health.maxhealth > 0 then
        frac = (health.currenthealth or health.maxhealth) / health.maxhealth
        if frac < 0 then
            frac = 0
        elseif frac > 1 then
            frac = 1
        end
    end
    return {
        base_max = contrib.base_max,
        mult = contrib.mult,
        applied_max = contrib.applied_max,
        fraction = frac,
    }
end

--- Restore from a save payload WITHOUT re-applying on top of the saved max.
-- The saved fraction is DEFFERED: it is consumed exactly once by the next
-- apply_contribution after the official components have finished loading.
function M.deserialize(contrib, data)
    if contrib == nil then
        return false
    end
    if type(data) ~= "table" then
        return false
    end
    contrib.base_max = data.base_max
    contrib.mult = data.mult or 1
    contrib.applied_max = data.applied_max
    contrib.active = data.applied_max ~= nil
    contrib.saved_fraction = tonumber(data.fraction)
    contrib.restored = false
    return true
end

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
