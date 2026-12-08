-- Scrappy Werepig pickup chains and collapse M7. Resource prefabs reuse DST animations.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local ipairs = api.ipairs
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local Assets, PrefabFiles
    local options = { trace = false }
    local function GetModConfigData(key)
        return options[key]
    end
    Assets = {
        Asset("ANIM", "anim/gears.zip"),
        Asset("ANIM", "anim/wagpunk_bits.zip"),
    }
    PrefabFiles = { "asc_daywalker2_aim", "asc_daywalker2_m7_art" }

    local pickup = require("ascension.bosses.daywalker2.controller")
    pickup.trace = GetModConfigData("trace") == true
    local collapse = require("ascension.bosses.daywalker2.m7")
    collapse.trace = pickup.trace

    for _, state in ipairs(pickup.states) do
        AddStategraphState("daywalker2", state)
    end
    for _, state in ipairs(collapse.states) do
        AddStategraphState("daywalker2", state)
    end
    AddStategraphPostInit("daywalker2", pickup.Install)
    AddStategraphPostInit("daywalker2", collapse.Install)
    AddPrefabPostInit("daywalker2", function(inst)
        if GLOBAL.TheWorld.ismastersim then
            pickup.Attach(inst)
            collapse.Attach(inst)
        end
    end)

    return Assets, PrefabFiles
end
