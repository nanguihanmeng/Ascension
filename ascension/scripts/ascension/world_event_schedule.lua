-- Module: ascension.world_event_schedule
-- Responsibility: Select an eligible world event and its shard and player target.
-- Context: pure
-- Exports: block_reason, choose_event, target

local M = {}

--- Disabled events supply false. An invasion takes priority without queuing the moon event.
function M.choose_event(invasion, fullmoon)
    if invasion then
        if fullmoon then
            return invasion, { event_type = fullmoon, reason = "slot-conflict" }
        end
        return invasion
    end
    return fullmoon or nil
end

--- Read the coordinator's dates after it has established the onboarding start day.
function M.block_reason(schedule, ctx, day)
    if day < schedule.onboarding_start_day + schedule.onboarding_days then
        return "onboarding"
    end
    if day < schedule.first_eligible_day then
        return "too-early"
    end
    if schedule.last_event_day ~= nil and day < schedule.last_event_day + schedule.cooldown_days then
        return "cooldown", schedule.last_event_day + schedule.cooldown_days - day
    end
    if ctx.boss_nearby == true then
        return "boss-nearby"
    end
    if ctx.no_eligible == true then
        return "no-eligible-player"
    end
end

--- Player age is expressed in WORLD DAYS by the caller. The integration layer
-- converts the engine Age (seconds) to days BEFORE calling update(); this
-- module never converts seconds and never changes the 7-day floor.
local function valid_players(players, min_age_days)
    local out = {}
    for i = 1, #players do
        local p = players[i]
        local age = tonumber(p.age_days) or 0
        if age >= min_age_days and not p.ghost and p.id ~= nil then
            out[#out + 1] = p
        end
    end
    return out
end

local function first_shard(eligible)
    local shard = nil
    for _, p in ipairs(eligible) do
        local s = tostring(p.shard or "1")
        if shard == nil or s < shard then
            shard = s
        end
    end
    return shard
end

--- Compare shard and player IDs as strings. Return nil, nil if no player qualifies.
function M.target(players, min_age_days)
    local eligible = valid_players(players or {}, min_age_days)
    local shard = first_shard(eligible)
    if shard == nil then
        return nil, nil
    end
    local target = nil
    for _, p in ipairs(eligible) do
        if tostring(p.shard or "1") == shard then
            local id = tostring(p.id)
            if target == nil or id < target then
                target = id
            end
        end
    end
    return shard, target
end

return M
