-- Bearger C1 to C3 and independent M7. Bundled animations live in anim/bearger/.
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
        Asset("ANIM", "anim/bearger/asc_bearger_c1.zip"),
        Asset("ANIM", "anim/bearger/asc_bearger_ground.zip"),
        Asset("ANIM", "anim/bearger/asc_bearger_c2.zip"),
    }
    PrefabFiles = { "asc_bearger_soil" }
    Assets[#Assets + 1] = Asset("ANIM", "anim/bearger/asc_bearger_c3.zip")
    PrefabFiles[#PrefabFiles + 1] = "asc_bearger_c3_fx"
    local C = require("ascension.bosses.bearger.c1")
    C.install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    local C2 = require("ascension.bosses.bearger.c2")
    C2.install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    local C3 = require("ascension.bosses.bearger.c3")
    C3.install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    Assets[#Assets + 1] = Asset("ANIM", "anim/bearger/asc_bearger_m7.zip")
    PrefabFiles[#PrefabFiles + 1] = "asc_bearger_m7_fx"
    local M7 = require("ascension.bosses.bearger.m7")
    M7.install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
    })
    AddPrefabPostInit("bearger", function(inst)
        if G.TheWorld.ismastersim then
            inst:DoTaskInTime(0, function()
                if inst:IsValid() then
                    C.attach(inst)
                    C2.attach(inst)
                    C3.attach(inst)
                    M7.attach(inst)
                end
            end)
        end
    end)

    return Assets, PrefabFiles
end
