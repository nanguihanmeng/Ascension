-- Ordinary Deerclops chains and M7. See the adapter, presentation and anim/deerclops/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles

    local G = GLOBAL
    Assets = { Asset("ANIM", "anim/deerclops/asc_deer_combo.zip"), Asset("ANIM", "anim/deerclops/asc_deer_ground.zip") }
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_c3.zip")
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_c3_ground.zip")
    PrefabFiles = { "asc_deer_visual", "asc_deer_ground" }
    PrefabFiles[#PrefabFiles + 1] = "asc_deer_c3_fx"
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_m6.zip")
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_m6_ground.zip")
    PrefabFiles[#PrefabFiles + 1] = "asc_deer_m6"
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_m7.zip")
    Assets[#Assets + 1] = Asset("ANIM", "anim/deerclops/asc_deer_m7_ice.zip")
    PrefabFiles[#PrefabFiles + 1] = "asc_deer_m7_fx"
    require("ascension.bosses.deerclops.m7").install({
        AddStategraphState = AddStategraphState,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    local Presentation = require("ascension.bosses.deerclops.presentation")
    local Adapter = require("ascension.bosses.deerclops.adapter")
    Presentation.install({
        AddStategraphState = AddStategraphState,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    require("ascension.bosses.deerclops.c3").install({
        AddStategraphState = AddStategraphState,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    require("ascension.bosses.deerclops.m6").install({
        AddStategraphState = AddStategraphState,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    AddPrefabPostInit("deerclops", function(inst)
        if not G.TheWorld.ismastersim then
            return
        end
        inst:DoTaskInTime(0, function()
            if inst:IsValid() then
                Adapter.attach(inst, true, true)
            end
        end)
    end)

    return Assets, PrefabFiles
end
