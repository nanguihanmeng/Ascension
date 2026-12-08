-- Dragonfly flight, ordinary chains and fireflow M7. Resource prefabs reuse DST animations.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local ipairs = api.ipairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    PrefabFiles = { "asc_df_slice_fx", "asc_df_seed", "asc_df_m7_fx" }

    local slice = require("ascension.bosses.dragonfly.flight")
    local ordinary = require("ascension.bosses.dragonfly.normal")
    local m7 = require("ascension.bosses.dragonfly.m7_fireflow")
    GLOBAL.STRINGS.NAMES.ASC_DF_SEED = "Dragonfly Ember Seed"
    for _, state in ipairs(slice.states) do
        AddStategraphState("dragonfly", state)
    end
    for _, state in ipairs(ordinary.states) do
        AddStategraphState("dragonfly", state)
    end
    AddStategraphState("dragonfly", m7.state)

    AddStategraphPostInit("dragonfly", function(sg)
        local native = sg.events.doattack.fn
        sg.events.doattack.fn = function(inst, data)
            local target = data and data.target
            if not m7.TryStart(inst, target) and not ordinary.TryStart(inst, target) then
                return native(inst, data)
            end
        end
    end)

    AddPrefabPostInit("dragonfly", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            for _, event in ipairs({ "death", "onremove", "entitysleep" }) do
                inst:ListenForEvent(event, slice.Clear)
                inst:ListenForEvent(event, ordinary.Clear)
                inst:ListenForEvent(event, m7.Clear)
            end
        end
    end)

    return Assets, PrefabFiles
end
