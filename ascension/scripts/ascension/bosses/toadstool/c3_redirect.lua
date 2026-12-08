-- A single ordinary C3 cast may lend its released wall one native hit.
-- This module only returns a real redirect target; native Combat owns damage.
local M = {}
local leases = setmetatable({}, { __mode = "k" })
local combatleases = setmetatable({}, { __mode = "k" })

local function living(entity)
    return entity ~= nil
        and entity.IsValid ~= nil
        and entity:IsValid()
        and entity.components ~= nil
        and entity.components.health ~= nil
        and not entity.components.health:IsDead()
        and entity.components.combat ~= nil
end

local function current(c, lease)
    local resource, entity = lease.resource, lease.entity
    return lease.active
        and not lease.used
        and c.active
        and c.chain == "C3"
        and c.inst == lease.owner
        and c.cast == lease.cast
        and c.c3_redirect == lease
        and leases[c] == lease
        and combatleases[lease.combat] == lease
        and (c.inst.prefab == "toadstool" or lease.confirm and c.inst.prefab == "toadstool_dark")
        and living(c.inst)
        and c.inst.components.combat == lease.combat
        and lease.combat.redirectdamagefn == lease.wrapper
        and resource.entity == entity
        and resource.owner == lease.owner
        and resource.cast == lease.cast
        and living(entity)
        and entity._asc_ts_owner == lease.owner
        and entity._asc_ts_cast == lease.cast
end

function M.install(c, resource, qualifies, on_redirect)
    if
        c == nil
        or c.chain ~= "C3"
        or not c.active
        or c.cast == nil
        or not living(c.inst)
        or (c.inst.prefab ~= "toadstool" and (c.inst.prefab ~= "toadstool_dark" or type(on_redirect) ~= "function"))
    then
        return nil, "not-active-ordinary-C3"
    end
    if
        (leases[c] ~= nil and leases[c].active)
        or (combatleases[c.inst.components.combat] ~= nil and combatleases[c.inst.components.combat].active)
        or (c.c3_redirect ~= nil and c.c3_redirect.active)
    then
        return nil, "redirect-lease-already-active"
    end
    if
        type(qualifies) ~= "function"
        or type(resource) ~= "table"
        or resource.owner ~= c.inst
        or resource.cast ~= c.cast
        or not living(resource.entity)
        or resource.entity == c.inst
        or resource.entity._asc_ts_owner ~= c.inst
        or resource.entity._asc_ts_cast ~= c.cast
    then
        return nil, "invalid-redirect-resource"
    end
    local combat = c.inst.components.combat
    local lease = {
        active = true,
        used = false,
        owner = c.inst,
        cast = c.cast,
        resource = resource,
        entity = resource.entity,
        combat = combat,
        previous = combat.redirectdamagefn,
        confirm = on_redirect ~= nil,
    }
    lease.wrapper = function(victim, attacker, damage, weapon, stimuli, spdamage)
        -- Existing redirects keep their priority and exact native arguments,
        -- including when this closure has become stale after cleanup.
        if lease.previous ~= nil then
            local target = lease.previous(victim, attacker, damage, weapon, stimuli, spdamage)
            if target then
                return target
            end
        end
        if victim ~= lease.owner or lease.evaluating or not current(c, lease) then
            return nil
        end
        lease.evaluating = true
        local accepted = qualifies(c, resource, attacker, damage, weapon, stimuli, spdamage)
        lease.evaluating = false
        -- The qualifier may synchronously release or supersede the cast.
        if not accepted or not current(c, lease) then
            return nil
        end
        lease.used = true
        if on_redirect then
            on_redirect(lease, attacker, weapon)
        end
        c:Trace("M6-side-redirect", {
            resource = lease.entity.GUID,
            attacker = attacker ~= nil and attacker.GUID or false,
            input_damage = damage,
            weapon = weapon ~= nil and weapon.GUID or false,
            consumed_once = true,
        })
        return lease.entity
    end
    leases[c] = lease
    combatleases[combat] = lease
    c.c3_redirect = lease
    combat.redirectdamagefn = lease.wrapper
    return lease
end

function M.clear(c)
    local lease = c ~= nil and leases[c] or nil
    if lease == nil then
        return false
    end
    -- Deactivate before any field restoration can trigger another callback.
    lease.active = false
    if lease.combat.redirectdamagefn == lease.wrapper then
        lease.combat.redirectdamagefn = lease.previous
    end
    if c.c3_redirect == lease then
        c.c3_redirect = nil
    end
    if combatleases[lease.combat] == lease then
        combatleases[lease.combat] = nil
    end
    leases[c] = nil
    return true
end

return M
