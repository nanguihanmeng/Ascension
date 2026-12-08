-- Mutated Deerclops chains and M7 share the controller entry. See anim/mutateddeerclops/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local options = { independent_m7 = true, ordinary_chain = "NORMAL" }
    local function GetModConfigData(key)
        return options[key]
    end
    local G = GLOBAL
    Assets = {
        Asset("ANIM", "anim/mutateddeerclops/asc_md_c1.zip"),
        Asset("ANIM", "anim/mutateddeerclops/asc_md_c2.zip"),
        Asset("ANIM", "anim/mutateddeerclops/asc_md_c3.zip"),
        Asset("ANIM", "anim/mutateddeerclops/asc_md_firecolumn.zip"),
        Asset("ANIM", "anim/mutateddeerclops/asc_md_walk_stop.zip"),
        Asset("ANIM", "anim/deerclops_mutated.zip"),
        Asset("ANIM", "anim/deerclops_mutated_actions.zip"),
    }
    Assets[#Assets + 1] = Asset("ANIM", "anim/mutateddeerclops/asc_md_m7_body.zip")
    Assets[#Assets + 1] = Asset("ANIM", "anim/mutateddeerclops/asc_md_m7_fx.zip")
    PrefabFiles = { "asc_md_resources", "asc_md_catastrophe", "asc_md_cat_front" }
    local controller = require("ascension.bosses.mutateddeerclops.controller")
    controller.install({
        State = G.State,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    AddPrefabPostInit("mutateddeerclops", function(inst)
        if G.TheWorld.ismastersim then
            inst._asc_md_m7_enabled = GetModConfigData("independent_m7") ~= false
            controller.attach(inst)
        end
    end)

    return Assets, PrefabFiles
end
