-- Klaus and his red and blue deer. See ordinary.lua, m7.lua and anim/klaus/.
return function(api)
    local GLOBAL = api.GLOBAL
    local require = api.require
    local Asset = api.Asset
    local ipairs = api.ipairs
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
        Asset("ANIM", "anim/klaus/asc_kl_chain.zip"),
        Asset("ANIM", "anim/klaus_build.zip"),
        Asset("ANIM", "anim/deer_fire_circle.zip"),
        Asset("ANIM", "anim/campfire_fire.zip"),
        Asset("ANIM", "anim/deer_ice_circle.zip"),
        Asset("ANIM", "anim/deerclops_icespike.zip"),
        Asset("ANIM", "anim/lavaarena_fire_fx.zip"),
        Asset("ANIM", "anim/deer_ice_fx.zip"),
        Asset("ANIM", "anim/deer_fire_flakes.zip"),
        Asset("ANIM", "anim/deer_ice_flakes.zip"),
    }
    PrefabFiles = { "asc_kl_resources" }
    G.STRINGS.NAMES.ASC_KL_ANCHOR = "Chain Anchor"
    G.STRINGS.CHARACTERS.GENERIC.DESCRIBE.ASC_KL_ANCHOR = "Break the lock to stop the remaining flames."
    local controller = require("ascension.bosses.klaus.controller")
    local ordinary = require("ascension.bosses.klaus.ordinary")
    local deer_cast = require("ascension.bosses.klaus.deer_cast")
    local catastrophe = require("ascension.bosses.klaus.m7")
    local api = {
        State = G.State,
        TimeEvent = G.TimeEvent,
        EventHandler = G.EventHandler,
        AddStategraphState = AddStategraphState,
        AddStategraphPostInit = AddStategraphPostInit,
    }
    controller.install(api)
    ordinary.install(api)
    deer_cast.install(api)
    catastrophe.install(api)
    AddPrefabPostInit("klaus", function(inst)
        if G.TheWorld.ismastersim then
            controller.attach(inst, GetModConfigData("ordinary_chain") or "NORMAL")
            ordinary.attach(inst._asc_kl)
            catastrophe.attach(inst._asc_kl)
        end
    end)
    for _, name in ipairs({ "deer_red", "deer_blue" }) do
        AddPrefabPostInit(name, function(inst)
            if G.TheWorld.ismastersim then
                controller.attach_deer(inst)
                deer_cast.attach(inst)
            end
        end)
    end

    return Assets, PrefabFiles
end
