local echoes = require("ascension.bosses.stalker_atrium.echo_lifecycle")
local M = {}

local function valid(e)
    return e and e:IsValid()
end

function M.Protect(inst, state)
    local health = inst.components.health
    state.health = health
    state.redirect, state.setval = health.redirect, health.SetVal
    local function defer(cause, afflicter)
        if not state.death then
            state.death = { cause = cause, afflicter = afflicter }
        end
    end
    state.redirect_guard = function(owner, amount, overtime, cause, invincible, afflicter, absorb)
        if amount < 0 then
            if health.currenthealth + amount <= 0 then
                defer(cause, afflicter)
            end
            return true
        end
        return state.redirect and state.redirect(owner, amount, overtime, cause, invincible, afflicter, absorb)
    end
    state.value_guard = function(component, value, cause, afflicter)
        if value <= 0 then
            defer(cause, afflicter)
            return
        end
        if value < component.currenthealth then
            return
        end
        return state.setval(component, value, cause, afflicter)
    end
    health.redirect = state.redirect_guard
    health.SetVal = state.value_guard
    inst.entity:SetCanSleep(false)
    inst._asc_m7_protection = state
end

function M.Release(inst, state, removed)
    local health = state.health
    if not health then
        return
    end
    state.health = nil
    if health.redirect == state.redirect_guard then
        health.redirect = state.redirect
    end
    if health.SetVal == state.value_guard then
        health.SetVal = state.setval
    end
    if inst._asc_m7_protection == state then
        inst._asc_m7_protection = nil
    end
    if not removed and valid(inst) then
        inst.entity:SetCanSleep(true)
        if state.death then
            return state.death
        end
    end
end

function M.ReplayDeath(inst, death)
    if death and valid(inst) and not inst.components.health:IsDead() then
        inst.components.health:SetVal(0, death.cause, valid(death.afflicter) and death.afflicter or nil)
    end
end

-- These callbacks are called from the existing ordinary handoff and offer paths.
function M.Handoff(inst, cast, native)
    if cast and cast.reason == "arrived" then
        inst._asc_m7_native_before = true
    end
    if inst._asc_m7_native_due then
        inst._asc_m7_native_due = nil
        inst:PushEvent("asc_stalker_m7_native_after", { name = native })
    end
end

function M.Eligible(inst, target)
    local shield = inst._asc_stalker_selection
    return not inst._asc_m7_used
        and inst._asc_m7_native_before
        and shield
        and (shield.epoch or 0) > 0
        and not inst._asc_weave
        and not inst._asc_weave_handoff
        and not inst._asc_m7_protection
        and echoes.Count(inst) == 0
        and not echoes.Pending(inst)
        and not inst._asc_stalker_dialogue
        and not inst.hasshield
        and inst.channelertask == nil
        and not inst.components.timer:TimerExists("channelers_cd")
        and inst.components.commander:GetNumSoldiers() == 0
        and inst:IsNearAtrium()
        and inst:IsNearAtrium(target)
end

function M.Attach(inst)
    local save, load, post = inst.OnSave, inst.OnLoad, inst.OnLoadPostPass
    inst.OnSave = function(owner, data)
        local refs = save and save(owner, data)
        data.asc_stalker_m7_used = owner._asc_m7_used or nil
        local active = owner._asc_m7_protection
        if active and active.death then
            local source = active.death.afflicter
            data.asc_stalker_m7_death = { cause = active.death.cause, source = valid(source) and source.GUID or nil }
            if valid(source) then
                refs = refs or {}
                refs[#refs + 1] = source.GUID
            end
        end
        return refs
    end
    inst.OnLoad = function(owner, data)
        if data then
            owner._asc_m7_used = data.asc_stalker_m7_used == true or nil
        end
        if load then
            load(owner, data)
        end
    end
    inst.OnLoadPostPass = function(owner, ents, data)
        if post then
            post(owner, ents, data)
        end
        local request = data and data.asc_stalker_m7_death
        if request then
            local source = ents[request.source]
            M.ReplayDeath(owner, { cause = request.cause, afflicter = source and source.entity })
        end
    end
end

return M
