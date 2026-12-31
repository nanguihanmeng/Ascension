-- Module: ascension.engine.encounter_participants
-- Responsibility: Maintain confirming seats and promote valid late arrivals by player identity.
-- Context: server
-- Exports: admit, identity, promote, prune, restore, restore_by_identity, serializable_identity
-- Owns: encounter participant membership, seat order and counted identities.

local M = {}

function M.identity(entity)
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

function M.serializable_identity(id)
    return type(id) == "string" and (id:sub(1, 7) == "userid:" or id:sub(1, 5) == "guid:")
end

function M.restore(fight, entity)
    if entity == nil then
        return false
    end
    fight.participants[entity] = true
    fight.targets[entity] = true
    for _, seated in ipairs(fight.order) do
        if seated == entity then
            return true
        end
    end
    table.insert(fight.order, entity)
    return true
end

function M.restore_by_identity(fight, entity)
    local id = M.identity(entity)
    for index, previous in ipairs(fight.order) do
        if M.identity(previous) == id then
            fight.participants[previous] = nil
            fight.targets[previous] = nil
            fight.order[index] = entity
            fight.participants[entity] = true
            fight.targets[entity] = true
            return true
        end
    end
    return M.restore(fight, entity)
end

--- Only the capped confirming seats are visited, never the world or the target set.
function M.prune(fight, validate)
    local order, identities = {}, {}
    for _, entity in ipairs(fight.order) do
        local id = M.identity(entity)
        if fight.participants[entity] then
            if not identities[id] and validate(fight, entity) then
                order[#order + 1] = entity
                identities[id] = true
            else
                fight.participants[entity] = nil
                fight.targets[entity] = nil
            end
        end
    end
    fight.order, fight.counted_ids, fight.n_participants = order, identities, #order
end

function M.admit(fight, entity, cap, validate)
    if fight.participants[entity] then
        return true
    end
    M.prune(fight, validate)
    local id = M.identity(entity)
    if fight.counted_ids[id] then
        return M.restore_by_identity(fight, entity)
    end
    if fight.n_participants >= cap then
        return false, "cap"
    end
    M.restore(fight, entity)
    fight.counted_ids[id] = true
    fight.n_participants = fight.n_participants + 1
    return true
end

local function promote_one(fight, entity, cap, now, stable, validate)
    local since = fight.late_pending[entity]
    if since == nil or not validate(fight, entity) then
        return false, false
    end
    local id = M.identity(entity)
    if fight.counted_ids[id] then
        return false, false
    end
    if fight.lock.n >= cap then
        return false, false
    end
    if now - since < stable then
        return false, true
    end
    fight.lock.n = fight.lock.n + 1
    M.restore(fight, entity)
    fight.counted_ids[id] = true
    fight.n_participants = math.max(fight.n_participants, fight.lock.n)
    return true, false
end

function M.promote(fight, cap, now, stable, validate)
    local keep, promoted = {}, 0
    for _, entity in ipairs(fight.late_order) do
        local admitted, pending = promote_one(fight, entity, cap, now, stable, validate)
        if admitted then
            promoted = promoted + 1
        end
        if pending then
            keep[#keep + 1] = entity
        else
            fight.late_pending[entity] = nil
        end
    end
    fight.late_order = keep
    return promoted
end

return M
