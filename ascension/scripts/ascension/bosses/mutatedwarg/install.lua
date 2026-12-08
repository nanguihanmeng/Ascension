-- Mutated Warg uses one controller for three ordinary chains and M7. See anim/mutatedwarg/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local options = { ordinary_chain = "NORMAL" }
    local function GetModConfigData(key)
        return options[key]
    end
    local G = GLOBAL
    Assets = {
        Asset("ANIM", "anim/mutatedwarg/asc_mw_c1.zip"),
        Asset("ANIM", "anim/mutatedwarg/asc_mw_c3.zip"),
        Asset("ANIM", "anim/mutatedwarg/asc_mw_c2.zip"),
        Asset("ANIM", "anim/mutatedwarg/asc_mw_m7.zip"),
    }
    PrefabFiles = { "asc_mw_fx" }
    local C = require("ascension.bosses.mutatedwarg.controller")
    C.install({
        State = G.State,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    AddPrefabPostInit("mutatedwarg", function(inst)
        if G.TheWorld.ismastersim then
            C.attach(inst)
        end
    end)

    return Assets, PrefabFiles
end
