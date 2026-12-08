local M = {}
local MATURITY, LIFETIME = 0.8, 10
local PLANS = {
    C1 = { move = "M3", count = 1 },
    C3 = { move = "M6", count = 2 },
}

local function current(inst, cast)
    return cast ~= nil and inst._asc_df_normal == cast and (cast.source_owner == nil or cast.source_owner == inst)
end

local function owns(inst, cast, source)
    return current(inst, cast)
        and source ~= nil
        and source.cast == cast
        and cast.sources ~= nil
        and cast.sources[source.slot] == source
end

function M.Plant(inst, cast, slot, entity, now)
    if not current(inst, cast) or cast.sources_claimed then
        return
    end
    local plan = PLANS[cast.chain]
    if plan == nil or (slot ~= 1 and slot ~= plan.count) then
        return
    end
    if entity == nil or not entity:IsValid() or entity._asc_df_source_planted then
        return
    end
    cast.sources = cast.sources or {}
    if cast.sources[slot] ~= nil then
        return
    end

    local source = {
        cast = cast,
        slot = slot,
        entity = entity,
        mature_at = now + MATURITY,
        expires = now + LIFETIME,
    }
    entity._asc_df_source_planted = true
    cast.source_owner = inst
    cast.sources[slot] = source
    return source
end

function M.Invalidate(inst, cast, source)
    if not owns(inst, cast, source) or source.broken then
        return false
    end
    source.broken = true
    return true
end

function M.Live(inst, cast, source, now)
    return owns(inst, cast, source) and not source.broken and now < source.expires and source.entity:IsValid()
end

function M.Mature(inst, cast, source, now)
    return M.Live(inst, cast, source, now) and now >= source.mature_at
end

function M.Claim(inst, cast, move, now)
    if not current(inst, cast) or cast.sources == nil or cast.sources_claimed then
        return
    end
    local plan = PLANS[cast.chain]
    if plan == nil or plan.move ~= move then
        return
    end

    local first, second = cast.sources[1], cast.sources[2]
    if not M.Mature(inst, cast, first, now) then
        return
    end
    if plan.count == 2 then
        if not M.Mature(inst, cast, second, now) or first.entity == second.entity then
            return
        end
    elseif second ~= nil then
        return
    end

    cast.sources_claimed = true
    return { first, second }
end

function M.TongueAngle(yaw, step, direction)
    return yaw - direction * (step - 1) * 30
end

return M
