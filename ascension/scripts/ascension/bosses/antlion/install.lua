-- Antlion chains, M7 and viewport RPC. Resource prefabs reuse DST animations.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local AddStategraphState = api.AddStategraphState
    local AddStategraphPostInit = api.AddStategraphPostInit
    local AddPrefabPostInit = api.AddPrefabPostInit
    local AddModRPCHandler = api.AddModRPCHandler
    local AddPlayerPostInit = api.AddPlayerPostInit
    local MOD_RPC = api.MOD_RPC
    local SendModRPCToServer = api.SendModRPCToServer
    local Assets, PrefabFiles
    local options = { m7_mode = "full", ordinary_chain = "NORMAL", screen_meteors = "on" }
    local function GetModConfigData(key)
        return options[key]
    end
    local G = GLOBAL
    Assets = {
        Asset("ANIM", "anim/sand_block.zip"),
        Asset("ANIM", "anim/sand_spike.zip"),
        Asset("ANIM", "anim/sand_splash_fx.zip"),
        Asset("ANIM", "anim/cavein_boulder.zip"),
        Asset("ANIM", "anim/swap_cavein_boulder.zip"),
        Asset("ANIM", "anim/cavein_dust_fx.zip"),
        Asset("ANIM", "anim/antlion_sinkhole.zip"),
    }
    PrefabFiles = { "asc_al_resources", "asc_al_m7_resources" }
    G.STRINGS.NAMES.ASC_AL_BANK = "Sand Bulwark"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.ASC_AL_BANK = "Breaking it should stop the sand."
    G.STRINGS.NAMES.ASC_AL_BED = "Moving Sand Bed"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.ASC_AL_BED = "The sand follows its crest."
    G.STRINGS.NAMES.ASC_AL_ROCK = "Sandstone Ridge"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.ASC_AL_ROCK = "The stone still holds the next fall."
    local viewport = require("ascension.bosses.antlion.viewport")
    viewport.install({
        AddModRPCHandler = AddModRPCHandler,
        AddPlayerPostInit = AddPlayerPostInit,
        rpc = function()
            return MOD_RPC().ascension_antlion.viewport
        end,
        sendRPC = function(id, ...)
            return SendModRPCToServer(id, ...)
        end,
    })
    G.STRINGS.NAMES.ASC_AL_M7_SOURCE = "Unstable Sand Layer"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.ASC_AL_M7_SOURCE = "The pressure is coming from here."
    local meteor = require("ascension.bosses.antlion.meteor")
    local m7 = require("ascension.bosses.antlion.m7")
    local controller = require("ascension.bosses.antlion.controller")
    controller.install({
        State = G.State,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    m7.install({
        State = G.State,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    })
    AddPrefabPostInit("antlion", function(inst)
        if G.TheWorld.ismastersim then
            controller.attach(inst)
            m7.attach(inst)
            meteor.attach(inst, GetModConfigData("screen_meteors") or "off")
        end
    end)

    return Assets, PrefabFiles
end
