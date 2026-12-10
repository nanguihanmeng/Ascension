-- Both Toadstool variants use this controller. dark_counter.lua owns the dark counter. See anim/toadstool/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local G = GLOBAL
    Assets = {
        Asset("ANIM", "anim/toadstool/asc_ts_c1.zip"),
        Asset("ANIM", "anim/toadstool/asc_ts_c2.zip"),
        Asset("ANIM", "anim/toadstool/asc_ts_c3.zip"),
        Asset("ANIM", "anim/toadstool/asc_ts_m7.zip"),
        Asset("ANIM", "anim/toadstool/asc_ts_dark_c3.zip"),
    }
    PrefabFiles = { "asc_ts_resources" }
    local controller = require("ascension.bosses.toadstool.controller")
    controller.install({
        State = G.State,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    local function register(prefab)
        AddPrefabPostInit(prefab, function(inst)
            if G.TheWorld.ismastersim then
                controller.attach(inst)
            end
        end)
    end
    register("toadstool")
    register("toadstool_dark")

    return Assets, PrefabFiles
end
