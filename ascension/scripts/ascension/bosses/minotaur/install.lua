-- Ancient Guardian ordinary chains and M7. The selector integrates with the native brain. See anim/minotaur/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local AddBrainPostInit = api.AddBrainPostInit
    local Assets, PrefabFiles
    local G = GLOBAL
    Assets = {
        Asset("ANIM", "anim/minotaur/asc_mino_g2_guard.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_wave.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_sweep.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_sweep_ground.zip"),
        Asset("ANIM", "anim/minotaur/asc_minotaur_body.zip"),
        Asset("ANIM", "anim/minotaur/asc_minotaur_warning.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_body.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_ground.zip"),
        Asset("ANIM", "anim/sand_spike.zip"),
        Asset("ANIM", "anim/sand_splash_fx.zip"),
        Asset("ANIM", "anim/minotaur/asc_mino_g2_spike.zip"),
    }
    Assets[#Assets + 1] = Asset("ANIM", "anim/minotaur/asc_mino_m7_body.zip")
    Assets[#Assets + 1] = Asset("ANIM", "anim/minotaur/asc_mino_m7_ground.zip")
    PrefabFiles = {
        "asc_mino_g2_sweep_objects",
        "asc_minotaur_objects",
        "asc_mino_g2_objects",
        "asc_mino_m7_objects",
        "asc_mino_m7_cataclysm",
    }
    local A = require("ascension.bosses.minotaur.adapter")
    require("ascension.bosses.minotaur.presentation").install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    require("ascension.bosses.minotaur.ordinary_presentation").install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    require("ascension.bosses.minotaur.m7_presentation").install({
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    require("ascension.bosses.minotaur.selector").install({ AddBrainPostInit = AddBrainPostInit })
    AddPrefabPostInit("minotaur", function(inst)
        if not G.TheWorld.ismastersim then
            return
        end
        require("ascension.bosses.minotaur.ordinary").attach(inst)
        require("ascension.bosses.minotaur.m7").attach(inst)
        inst:DoTaskInTime(0, function()
            if inst:IsValid() then
                A.attach(inst)
            end
        end)
    end)

    return Assets, PrefabFiles
end
