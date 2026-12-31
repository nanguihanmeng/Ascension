-- Module: modmain
-- Responsibility: Load Ascension modules and connect them to the DST mod environment.
-- Context: shared
-- Exports: native
-- Owns: publication of GLOBAL.ascension_runtime and the DST Assets and PrefabFiles entry values.

local GLOBAL = GLOBAL
local require = GLOBAL.require
local pcall = GLOBAL.pcall
local type = GLOBAL.type
local table = GLOBAL.table
local tostring = GLOBAL.tostring
local rawget = GLOBAL.rawget
local rawset = GLOBAL.rawset

local NAMESPACE = "ascension"
local composed, missing = {}, {}

local function load_module(modname, relpath, loader)
    local ok, mod = pcall(loader)
    if ok and mod ~= nil then
        composed[modname] = mod
        return
    end
    local reason = tostring(mod)
    if type(modimport) == "function" then
        local imported, result = pcall(modimport, relpath)
        if imported and result ~= nil then
            composed[modname] = result
            return
        end
        reason = "require: " .. reason .. " ; modimport: " .. tostring(result)
    end
    missing[#missing + 1] = modname .. " (" .. reason .. ")"
end

load_module("ascension.constants", "scripts/ascension/constants.lua", function()
    return require("ascension.constants")
end)
load_module("ascension.progression", "scripts/ascension/progression.lua", function()
    return require("ascension.progression")
end)
load_module("ascension.config", "scripts/ascension/config.lua", function()
    return require("ascension.config")
end)
load_module("ascension.scaling", "scripts/ascension/scaling.lua", function()
    return require("ascension.scaling")
end)
load_module("ascension.budgets", "scripts/ascension/budgets.lua", function()
    return require("ascension.budgets")
end)
load_module("ascension.catalog", "scripts/ascension/catalog.lua", function()
    return require("ascension.catalog")
end)
load_module("ascension.localization", "scripts/ascension/localization.lua", function()
    return require("ascension.localization")
end)
load_module("ascension.compat", "scripts/ascension/compat.lua", function()
    return require("ascension.compat")
end)
load_module("ascension.world_events", "scripts/ascension/world_events.lua", function()
    return require("ascension.world_events")
end)
load_module("ascension.engine.geometry", "scripts/ascension/engine/geometry.lua", function()
    return require("ascension.engine.geometry")
end)
load_module("ascension.engine.health", "scripts/ascension/engine/health.lua", function()
    return require("ascension.engine.health")
end)
load_module("ascension.engine.encounter", "scripts/ascension/engine/encounter.lua", function()
    return require("ascension.engine.encounter")
end)
load_module("ascension.engine.world", "scripts/ascension/engine/world.lua", function()
    return require("ascension.engine.world")
end)
load_module("ascension.engine.registry", "scripts/ascension/engine/registry.lua", function()
    return require("ascension.engine.registry")
end)
load_module("ascension.engine.rate_budget", "scripts/ascension/engine/rate_budget.lua", function()
    return require("ascension.engine.rate_budget")
end)
load_module("ascension.engine.enemy_growth", "scripts/ascension/engine/enemy_growth.lua", function()
    return require("ascension.engine.enemy_growth")
end)
load_module("ascension.engine.player_options", "scripts/ascension/engine/player_options.lua", function()
    return require("ascension.engine.player_options")
end)
load_module("ascension.engine.world_events_runtime", "scripts/ascension/engine/world_events_runtime.lua", function()
    return require("ascension.engine.world_events_runtime")
end)
load_module("ascension.engine.shard_registration", "scripts/ascension/engine/shard_registration.lua", function()
    return require("ascension.engine.shard_registration")
end)
load_module("ascension.engine.join_summary", "scripts/ascension/engine/join_summary.lua", function()
    return require("ascension.engine.join_summary")
end)
load_module(
    "ascension.engine.simulation_registration",
    "scripts/ascension/engine/simulation_registration.lua",
    function()
        return require("ascension.engine.simulation_registration")
    end
)
load_module("ascension.engine.boss_registration", "scripts/ascension/engine/boss_registration.lua", function()
    return require("ascension.engine.boss_registration")
end)
load_module("ascension.startup", "scripts/ascension/startup.lua", function()
    return require("ascension.startup")
end)

local runtime = {
    VERSION = modinfo.version,
    NAMESPACE = NAMESPACE,
    constants = composed["ascension.constants"],
    progression = composed["ascension.progression"],
    config = composed["ascension.config"],
    scaling = composed["ascension.scaling"],
    budgets = composed["ascension.budgets"],
    catalog = composed["ascension.catalog"],
    localization = composed["ascension.localization"],
    compat = composed["ascension.compat"],
    events = composed["ascension.world_events"],
    geom = composed["ascension.engine.geometry"],
    health = composed["ascension.engine.health"],
    encounter = composed["ascension.engine.encounter"],
    engine_world = composed["ascension.engine.world"],
    registry = composed["ascension.engine.registry"],
    rate_budget = composed["ascension.engine.rate_budget"],
    ordinary = composed["ascension.engine.enemy_growth"],
    player_options = composed["ascension.engine.player_options"],
    optional = composed["ascension.engine.world_events_runtime"],
    status = "uninitialised",
    completed_registrations = 0,
    registration_counts = {},
}

PrefabFiles = { "ascension_player_glow" }

local function engine_global(name)
    if GLOBAL == nil or type(rawget) ~= "function" then
        return nil
    end
    return rawget(GLOBAL, name)
end

local function server_sim()
    local world = engine_global("TheWorld")
    return world ~= nil and world.ismastersim == true
end

local function world_component()
    local world = engine_global("TheWorld")
    if world == nil or world.components == nil then
        return nil
    end
    return world.components.ascension_world or nil
end

local function publish()
    if GLOBAL ~= nil and type(rawset) == "function" then
        rawset(GLOBAL, "ascension_runtime", runtime)
    end
end

local api = {
    namespace = NAMESPACE,
    GLOBAL = GLOBAL,
    modules = {
        shard_registration = composed["ascension.engine.shard_registration"],
        join_summary = composed["ascension.engine.join_summary"],
        simulation_registration = composed["ascension.engine.simulation_registration"],
        boss_registration = composed["ascension.engine.boss_registration"],
    },
    engine_global = engine_global,
    server_sim = server_sim,
    world_component = world_component,
    publish = publish,
    print = GLOBAL.print,
    string = GLOBAL.string,
    setmetatable = engine_global("setmetatable"),
    get_mod_config_data = GetModConfigData,
    add_prefab = AddPrefabPostInit,
    add_player = AddPlayerPostInit,
    add_shard = AddShardModRPCHandler,
    get_shard = GetShardModRPC,
    send_shard = SendModRPCToShard,
    add_stategraph_state = AddStategraphState,
    add_stategraph_postinit = AddStategraphPostInit,
    add_brain_postinit = AddBrainPostInit,
    add_mod_rpc_handler = AddModRPCHandler,
    add_class_postconstruct = AddClassPostConstruct,
    asset = Asset,
    ipairs = GLOBAL.ipairs,
    pairs = GLOBAL.pairs,
    require = require,
    load_boss_registry = function()
        return require("ascension.boss_registry")
    end,
    mod_rpc = function()
        return MOD_RPC
    end,
    send_mod_rpc_to_server = function(...)
        return SendModRPCToServer(...)
    end,
    get_release_lists = function()
        return Assets, PrefabFiles
    end,
    set_release_lists = function(assets, prefabs)
        Assets, PrefabFiles = assets, prefabs
    end,
}

local startup = composed["ascension.startup"]
if type(startup) == "table" and type(startup.start) == "function" then
    startup.start(runtime, api, missing)
else
    runtime.status = "degraded"
    runtime.install_phase = "module-load"
    runtime.failure_reason = "missing modules: " .. table.concat(missing, "; ")
    api.print("[Ascension] engine DISABLED: " .. runtime.failure_reason)
    publish()
end
