-- Moose/Goose chains and M7 share controller.lua. Resource prefabs reuse DST animations.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local ipairs = api.ipairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    PrefabFiles = { "asc_moose_feather", "asc_moose_dust", "asc_moose_storm_fx" }

    local moose = require("ascension.bosses.moose.controller")
    GLOBAL.STRINGS.NAMES.ASC_MOOSE_FEATHER = "Windbound Feather"
    GLOBAL.STRINGS.NAMES.ASC_MOOSE_STORM_FEATHER = "Windbound Feather"

    for _, state in ipairs(moose.states) do
        AddStategraphState("moose", state)
    end

    AddStategraphPostInit("moose", function(sg)
        local native = sg.events.doattack.fn
        sg.events.doattack.fn = function(inst, data)
            if not moose.TryStart(inst, data and data.target) then
                return native(inst, data)
            end
        end
    end)

    AddPrefabPostInit("moose", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            for _, event in ipairs({ "death", "onremove" }) do
                inst:ListenForEvent(event, moose.Clear)
            end
            inst:ListenForEvent("entitysleep", moose.Sleep)
        end
    end)

    return Assets, PrefabFiles
end
