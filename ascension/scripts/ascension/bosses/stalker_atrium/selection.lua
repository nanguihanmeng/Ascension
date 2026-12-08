local ground = require("ascension.bosses.stalker_atrium.ground")
local echoes = require("ascension.bosses.stalker_atrium.echo_lifecycle")
local M = {}
local TIMER = "channelers_cd"
local NEAR, SHIELD_RANGE = 6, 9
local MAX_SOLDIERS = 32

local function live(e)
    return e ~= nil
        and e:IsValid()
        and not e:IsInLimbo()
        and e.components.health ~= nil
        and not e.components.health:IsDead()
end

local function position(e)
    local x, _, z = e.Transform:GetWorldPosition()
    return { x = x, z = z }
end

local function timer(inst)
    return inst.components.timer and inst.components.timer.timers[TIMER]
end

local function soldiers(inst)
    local commander = inst.components.commander
    return commander and commander:GetNumSoldiers() or 0
end

local function shielded(inst)
    return inst.hasshield == true and soldiers(inst) > 0
end

local function observe(inst, state)
    local shield, current = shielded(inst), timer(inst)
    if shield then
        state.pending, state.ready = nil, nil
    elseif state.shield then
        -- Only a new native cooldown on this observed shield loss can authorize C4.
        state.pending = current ~= nil and current ~= state.timer and current or nil
        state.ready = nil
    elseif state.pending ~= nil and current ~= state.pending then
        state.pending = nil
    end
    state.shield, state.timer = shield, current
end

local function offset(plan, forward, side)
    return {
        x = plan.origin.x + plan.forward.x * forward + plan.perpendicular.x * side,
        z = plan.origin.z + plan.forward.z * forward + plan.perpendicular.z * side,
    }
end

local function basis(inst, target, side)
    local origin, p = position(inst), position(target)
    local dx, dz = p.x - origin.x, p.z - origin.z
    local distance = math.sqrt(dx * dx + dz * dz)
    if distance < 1e-6 then
        return
    end
    return {
        origin = origin,
        forward = { x = dx / distance, z = dz / distance },
        perpendicular = { x = -dz / distance, z = dx / distance },
        side = side or 1,
    },
        distance
end

local function guide_plan(inst, target, ritual)
    ritual = ritual or inst
    if not shielded(ritual) or soldiers(ritual) > MAX_SOLDIERS then
        return
    end
    local plan, distance = basis(inst, target)
    if not plan or distance > SHIELD_RANGE then
        return
    end
    local commander, best, best_distance = ritual.components.commander
    for _, guide in ipairs(commander:GetAllSoldiers("shadowchanneler")) do
        if guide.prefab == "shadowchanneler" and live(guide) and commander:IsSoldier(guide) then
            local p = position(guide)
            local dsq = (p.x - plan.origin.x) ^ 2 + (p.z - plan.origin.z) ^ 2
            if
                dsq <= 18 ^ 2
                and (not best or dsq < best_distance or (dsq == best_distance and guide.GUID < best.GUID))
            then
                best, best_distance = guide, dsq
            end
        end
    end
    if not best then
        return
    end
    local p = position(best)
    local side = (p.x - plan.origin.x) * plan.perpendicular.x + (p.z - plan.origin.z) * plan.perpendicular.z >= 0 and 1
        or -1
    for _, try_side in ipairs({ side, -side }) do
        plan.side = try_side
        plan.foot = offset(plan, 2.8, 2.8 * try_side)
        local root = offset(plan, 1.1, 0.6 * try_side)
        local approach = offset(plan, 1.5, 1.1 * try_side)
        if ground.Corridor(inst, root, plan.foot, 1.1) and ground.Corridor(inst, position(target), approach, 1.1) then
            plan.guide = best
            return plan
        end
    end
end

local function echo_plan(inst, target, stage)
    local plan = basis(inst, target)
    if not plan then
        return
    end
    local pair = echoes.Pair(inst)
    plan.echoes, plan.echo_stage = {}, stage
    for index, kind in ipairs({ "forest", "cave" }) do
        if not live(pair[kind]) then
            local side = index == 1 and 1 or -1
            for _, distance in ipairs({ 5.4, 4.2, 3.1 }) do
                local foot = offset(plan, -1.4, distance * side)
                if ground.Corridor(inst, plan.origin, foot, 1.4) then
                    plan.echoes[index] = foot
                    break
                end
            end
            if not plan.echoes[index] then
                return
            end
        end
    end
    return plan
end

local function wrist_plan(inst, target)
    local plan, distance = basis(inst, target)
    if not plan or distance > NEAR then
        return
    end
    for _, side in ipairs({ 1, -1 }) do
        plan.side = side
        plan.wrist = offset(plan, 2.3, 2 * side)
        local high = offset(plan, 1.5, -1.8 * side)
        if
            ground.Corridor(inst, offset(plan, 0.6, 0.5 * side), plan.wrist, 1.1)
            and ground.Corridor(inst, position(target), high, 1.1)
        then
            return plan
        end
    end
end

function M.EchoPlan(inst, owner, target, chain)
    if chain == "C2" then
        return guide_plan(inst, target, owner)
    elseif not shielded(owner) and timer(owner) == nil then
        if chain == "C4" then
            return wrist_plan(inst, target)
        end
        if chain == "C1" then
            return ground.Plan(inst, target)
        end
    end
end

function M.Attach(inst, offer)
    if inst._asc_stalker_selection then
        return
    end
    local state = { used = {}, count = 0, shield = shielded(inst), timer = timer(inst) }
    inst._asc_stalker_selection = state
    inst:ListenForEvent("soldierschanged", function()
        observe(inst, state)
        if offer then
            offer()
        end
    end)
    inst:ListenForEvent("newstate", function()
        observe(inst, state)
    end)
    inst:ListenForEvent("timerdone", function(_, data)
        if not data or data.name ~= TIMER then
            return
        end
        local pending = state.pending
        -- Native Timer stops its exact record before dispatching timerdone.
        local natural = live(inst)
            and pending ~= nil
            and not shielded(inst)
            and timer(inst) == nil
            and pending.timer == nil
            and not pending.paused
            and pending.end_time ~= nil
            and GetTime() >= pending.end_time
            and state.timer == pending
        state.pending, state.timer = nil, timer(inst)
        if natural then
            state.epoch = (state.epoch or 0) + 1
            state.ready = state.epoch
            if offer then
                offer()
            end
        end
    end)
    for _, event in ipairs({ "death", "onremove", "entitysleep" }) do
        inst:ListenForEvent(event, function()
            state.pending, state.ready, state.offered = nil, nil, nil
            state.shield, state.timer = shielded(inst), timer(inst)
        end)
    end
end

function M.Choose(inst, target)
    local state = inst._asc_stalker_selection
    if not state then
        return
    end
    state.offered = nil
    observe(inst, state)
    if
        not live(inst)
        or not live(target)
        or not target:HasTag("player")
        or target:HasTag("playerghost")
        or target:HasTag("ghost")
        or not inst.components.combat
        or inst.components.combat.target ~= target
        or not inst.components.combat:CanTarget(target)
        or (timer(inst) ~= nil and not shielded(inst))
    then
        return
    end
    local candidates = {}
    if shielded(inst) then
        candidates.C2 = guide_plan(inst, target)
    elseif not inst.hasshield then
        local stage = echoes.Pending(inst)
        if stage then
            candidates.C3 = echo_plan(inst, target, stage)
        end
        candidates.C1 = ground.Plan(inst, target)
        if state.ready then
            candidates.C4 = wrist_plan(inst, target)
        end
    end
    local chain
    if candidates.C3 then
        chain = "C3"
    else
        for _, key in ipairs({ "C1", "C2", "C4" }) do
            if candidates[key] and (not chain or (state.used[key] or 0) < (state.used[chain] or 0)) then
                chain = key
            end
        end
    end
    if chain then
        local plan = candidates[chain]
        plan.target, plan.window = target, chain == "C4" and state.ready or nil
        state.offered = { chain = chain, plan = plan }
        return chain, plan
    end
end

function M.Commit(inst, chain, plan)
    local state = inst._asc_stalker_selection
    if
        not state
        or not state.offered
        or state.offered.chain ~= chain
        or state.offered.plan ~= plan
        or not live(inst)
        or not live(plan.target)
        or inst.components.combat.target ~= plan.target
        or (timer(inst) ~= nil and not shielded(inst))
    then
        return false
    end
    observe(inst, state)
    if chain == "C2" then
        if not shielded(inst) or not live(plan.guide) or not inst.components.commander:IsSoldier(plan.guide) then
            return false
        end
    elseif inst.hasshield or (chain == "C4" and (not state.ready or plan.window ~= state.ready)) then
        return false
    elseif chain == "C3" and echoes.Pending(inst) ~= plan.echo_stage then
        return false
    end
    state.count = state.count + 1
    state.used[chain], state.offered = state.count, nil
    if chain == "C4" then
        state.ready = nil
    end
    return true
end

return M
