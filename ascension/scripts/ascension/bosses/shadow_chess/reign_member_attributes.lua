-- Module: ascension.bosses.shadow_chess.reign_member_attributes
-- Responsibility: Capture and return native combat attributes for one Reign member.
-- Context: server
-- Exports: allocate, capture, restore

local M = {}

--- Apply the temporary share and return the native component that received it.
function M.allocate(health, share)
    health:SetMaxHealth(share)
    return health
end

function M.capture(inst, allocated_health)
    local combat = inst.components.combat
    return {
        scale = inst.Transform:GetScale(),
        radius = inst:GetPhysicsRadius(0),
        damage = combat.defaultdamage,
        attackrange = combat.attackrange,
        hitrange = combat.hitrange,
        period = combat.min_attack_period,
        walkspeed = inst.components.locomotor.walkspeed,
        allocated_health = allocated_health,
    }
end

--- Restore the captured attributes of a live member whose round has ended.
--- Only the original summoner can have its temporary maximum returned on cancellation.
function M.restore(inst, base, restore_max, original_max, allocated_max)
    if base == nil then
        return
    end
    inst.Transform:SetScale(base.scale, base.scale, base.scale)
    local combat = inst.components.combat
    combat:SetDefaultDamage(base.damage)
    combat:SetRange(base.attackrange, base.hitrange)
    combat:SetAttackPeriod(base.period)
    inst.Physics:SetCapsule(base.radius, 1)
    inst.components.locomotor.walkspeed = base.walkspeed

    local health = inst.components.health
    if restore_max and health ~= nil and health == base.allocated_health and health.maxhealth == allocated_max then
        -- The native maxhealth property updates the replica. SetMaxHealth also heals.
        health.maxhealth = original_max
    end
end

return M
