-- Nightmare Werepig chains and M7. This hook preserves native fatigue. See anim/daywalker/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local ipairs = api.ipairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    Assets = {
        Asset("ANIM", "anim/daywalker/asc_dw_c1.zip"),
        Asset("ANIM", "anim/daywalker/asc_dw_normal.zip"),
        Asset("ANIM", "anim/daywalker/asc_dw_m7.zip"),
    }
    PrefabFiles = { "asc_daywalker_fx", "asc_daywalker_m7_fx" }

    local daywalker = require("ascension.bosses.daywalker.controller")
    local ultimate = require("ascension.bosses.daywalker.m7")
    for _, state in ipairs(daywalker.states) do
        AddStategraphState("daywalker", state)
    end
    for _, state in ipairs(ultimate.states) do
        AddStategraphState("daywalker", state)
    end

    AddStategraphPostInit("daywalker", function(sg)
        local attack = sg.events.doattack.fn
        sg.events.doattack.fn = function(inst, data)
            if inst._asc_dw_m7_active then
                return
            end
            local target = data and data.target
            if
                not inst._asc_daywalker
                and not inst.chained
                and inst.hostile
                and not inst.defeated
                and not inst.sg:HasStateTag("busy")
                and inst:IsFatigued()
            then
                inst.sg:GoToState("tired_pre")
                return
            end
            if not ultimate.TryStart(inst, target) and not daywalker.TryStart(inst, target) then
                return attack(inst, data)
            end
        end
    end)

    AddPrefabPostInit("daywalker", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            inst:ListenForEvent("newstate", daywalker.OnState)
            inst:ListenForEvent("entitysleep", daywalker.Sleep)
            inst:ListenForEvent("death", daywalker.Clear)
            inst:ListenForEvent("onremove", daywalker.Clear)
            inst:ListenForEvent("newstate", ultimate.OnState)
            inst:ListenForEvent("entitysleep", ultimate.Sleep)
            inst:ListenForEvent("death", ultimate.Clear)
            inst:ListenForEvent("onremove", ultimate.Clear)
        end
    end)

    return Assets, PrefabFiles
end
