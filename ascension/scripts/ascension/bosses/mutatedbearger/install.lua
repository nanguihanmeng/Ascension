-- Mutated Bearger uses the native bearger StateGraph. Resource prefabs reuse DST animations.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local ipairs = api.ipairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local options = { trace = false }
    local function GetModConfigData(key)
        return options[key]
    end
    PrefabFiles = { "asc_mbearger_attack_fx", "asc_mbearger_m7_fx" }

    local bearger = require("ascension.bosses.mutatedbearger.controller")
    local m7 = require("ascension.bosses.mutatedbearger.m7")
    bearger.trace = GetModConfigData("trace")
    m7.trace = bearger.trace

    for _, state in ipairs(bearger.states) do
        AddStategraphState("bearger", state)
    end
    for _, state in ipairs(m7.states) do
        AddStategraphState("bearger", state)
    end

    AddStategraphPostInit("bearger", function(sg)
        local native = sg.events.doattack.fn
        sg.events.doattack.fn = function(inst, data)
            local target = data and data.target
            if inst._asc_mbearger_m7 or not (m7.TryStart(inst, target) or bearger.TryStart(inst, target)) then
                return native(inst, data)
            end
        end
    end)

    AddPrefabPostInit("mutatedbearger", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            inst:ListenForEvent("entitysleep", bearger.Sleep)
            inst:ListenForEvent("onremove", bearger.Clear)
            inst:ListenForEvent("death", bearger.Clear)
            inst:ListenForEvent("newstate", bearger.NativeState)
            inst:ListenForEvent("entitysleep", m7.Sleep)
            inst:ListenForEvent("onremove", function(actor)
                m7.Clear(actor, "removed")
            end)
            inst:ListenForEvent("death", function(actor)
                m7.Clear(actor, "dead")
            end)
        end
    end)

    return Assets, PrefabFiles
end
