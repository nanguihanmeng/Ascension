-- Ascension / 升格
-- Version and player-facing settings: modinfo.lua.
-- Boss loading order: scripts/ascension/boss_registry.lua. Follow each install.lua
-- to the fight logic, engine registration and resources. Bundled archives are in anim/.
-- Presets and compatibility-adjusted settings: scripts/ascension/config.lua.
-- This entry connects those modules to the DST mod environment.
--
-- Import standard Lua functions from GLOBAL and look up engine objects when used.
-- TheWorld and TheShard may not exist yet at startup. Keep AddPrefabPostInit,
-- GetModConfigData and other mod registration functions in the mod environment.
-- Declare visible prefabs on both sides and attach gameplay on the master simulation.

local GLOBAL = GLOBAL

-- Standard library, imported explicitly (see SANDBOX RULE above).
local require = GLOBAL.require
local pcall = GLOBAL.pcall
local error = GLOBAL.error
local type = GLOBAL.type
local ipairs = GLOBAL.ipairs
local pairs = GLOBAL.pairs
local next = GLOBAL.next
local tostring = GLOBAL.tostring
local tonumber = GLOBAL.tonumber
local string = GLOBAL.string
local table = GLOBAL.table
local math = GLOBAL.math
local print = GLOBAL.print
local rawget = GLOBAL.rawget
local rawset = GLOBAL.rawset
-- setmetatable is NOT guaranteed in the mod sandbox: read it defensively so a
-- strict global metatable that raises on undeclared reads is never tripped.
local setmetatable = (type(rawget) == "function") and rawget(GLOBAL, "setmetatable") or nil

local NAMESPACE = "ascension"

-- { module name for require, path relative to the mod folder for modimport }
local MODULE_PATHS = {
    { "ascension.constants", "scripts/ascension/constants.lua" },
    { "ascension.progression", "scripts/ascension/progression.lua" },
    { "ascension.config", "scripts/ascension/config.lua" },
    { "ascension.scaling", "scripts/ascension/scaling.lua" },
    { "ascension.budgets", "scripts/ascension/budgets.lua" },
    { "ascension.catalog", "scripts/ascension/catalog.lua" },
    -- Player-facing text, compatibility, and event state machines.
    { "ascension.localization", "scripts/ascension/localization.lua" },
    { "ascension.compat", "scripts/ascension/compat.lua" },
    { "ascension.world_events", "scripts/ascension/world_events.lua" },
    -- Engine adapters.
    { "ascension.engine.geometry", "scripts/ascension/engine/geometry.lua" },
    { "ascension.engine.health", "scripts/ascension/engine/health.lua" },
    { "ascension.engine.encounter", "scripts/ascension/engine/encounter.lua" },
    { "ascension.engine.world", "scripts/ascension/engine/world.lua" },
    { "ascension.engine.registry", "scripts/ascension/engine/registry.lua" },
    { "ascension.engine.rate_budget", "scripts/ascension/engine/rate_budget.lua" },
    { "ascension.engine.enemy_growth", "scripts/ascension/engine/enemy_growth.lua" },
    { "ascension.engine.player_options", "scripts/ascension/engine/player_options.lua" },
    { "ascension.engine.world_events_runtime", "scripts/ascension/engine/world_events_runtime.lua" },
}

-- Try the documented module resolution first, then the official modimport
-- helper. A failure is RECORDED; it disables the engine rather than being
-- logged away as a success.
local function load_module(modname, relpath)
    local ok, mod = pcall(require, modname)
    if ok and mod ~= nil then
        return mod, nil
    end
    local require_err = tostring(mod)
    if type(modimport) == "function" then
        local ok2, mod2 = pcall(modimport, relpath)
        if ok2 and mod2 ~= nil then
            return mod2, nil
        end
        return nil, "require: " .. require_err .. " ; modimport: " .. tostring(mod2)
    end
    return nil, require_err
end

local composed = {}
local missing = {}
for _, entry in ipairs(MODULE_PATHS) do
    local mod, err = load_module(entry[1], entry[2])
    if mod == nil then
        table.insert(missing, entry[1] .. " (" .. err .. ")")
    else
        composed[entry[1]] = mod
    end
end

local ascension_runtime = {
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
}

PrefabFiles = { "ascension_player_glow" }

--------------------------------------------------------------------------
-- engine-global access (dynamic, never snapshotted)
--------------------------------------------------------------------------

--- Read an engine global at CALL time through rawget (strict-safe). rawget
--- bypasses a strict-globals metatable that raises on undeclared reads.
local function engine_global(name)
    if GLOBAL == nil or type(rawget) ~= "function" then
        return nil
    end
    return rawget(GLOBAL, name)
end

--- Whether this context is the authoritative master sim. The world is read
--- dynamically: it does not exist at load time.
local function server_sim()
    local world = engine_global("TheWorld")
    return world ~= nil and world.ismastersim == true
end

--- Resolve the live ascension_world component (nil before the world exists).
local function world_component()
    local world = engine_global("TheWorld")
    if world == nil or world.components == nil then
        return nil
    end
    return world.components.ascension_world or nil
end

--- Publish the runtime on the real global table. rawset is REQUIRED: under DST
--- strict.lua a plain `GLOBAL.ascension_runtime = ...` raises "assign to
--- undeclared variable" for a new name.
local function publish()
    if GLOBAL ~= nil and type(rawset) == "function" then
        rawset(GLOBAL, "ascension_runtime", ascension_runtime)
    end
end

--- Bilingual, non-crashing announcement. Missing TheNet / Announce falls back
--- to an honest console line rather than raising.
local function announce(msg)
    local net = engine_global("TheNet")
    if net ~= nil and type(net.Announce) == "function" then
        local ok = pcall(net.Announce, net, msg)
        if ok then
            return true
        end
    end
    print("[Ascension] " .. tostring(msg))
    return false
end

--------------------------------------------------------------------------
-- config: read EVERY UI key first, then normalise once
--------------------------------------------------------------------------

-- The ACTUAL enabled mod names. Verified source: ModManager:GetEnabledModNames
-- (scripts/mods.lua). We deliberately do NOT read the installed-but-inactive
-- KnownModIndex.
local function enabled_mod_names()
    local mm = engine_global("ModManager")
    if mm ~= nil and type(mm.GetEnabledModNames) == "function" then
        local ok, names = pcall(mm.GetEnabledModNames, mm)
        if ok and type(names) == "table" then
            return names
        end
    end
    return {}
end

--------------------------------------------------------------------------
-- RPC surface
--------------------------------------------------------------------------

--- Register the canonical summary / request shard handlers and resolve their
--- ids. Preserved SEPARATELY from the optional event channels.
local function install_shard_rpc()
    local rpc_summary, rpc_request = nil, nil
    if type(AddShardModRPCHandler) ~= "function" or type(GetShardModRPC) ~= "function" then
        return nil, nil
    end
    local summary_ok, summary_err = pcall(AddShardModRPCHandler, NAMESPACE, "summary", function(shardid, ...)
        local w = world_component()
        if w ~= nil and w.OnShardSummary ~= nil then
            w:OnShardSummary(shardid, ...)
        end
    end)
    local request_ok, request_err = pcall(AddShardModRPCHandler, NAMESPACE, "request", function(shardid, ...)
        local w = world_component()
        if w ~= nil and w.OnShardRequest ~= nil then
            w:OnShardRequest(shardid, ...)
        end
    end)
    if not summary_ok then
        print("[Ascension] shard summary RPC handler registration failed: " .. tostring(summary_err))
    end
    if not request_ok then
        print(
            "[Ascension] shard request RPC handler registration failed; late-join handshake disabled: "
                .. tostring(request_err)
        )
    end
    if summary_ok then
        local ok, rpc = pcall(GetShardModRPC, NAMESPACE, "summary")
        if ok then
            rpc_summary = rpc
        end
    end
    if request_ok then
        local ok, rpc = pcall(GetShardModRPC, NAMESPACE, "request")
        if ok then
            rpc_request = rpc
        end
    end
    return rpc_summary, rpc_request
end

--- Build the EXPLICIT mod environment that `Optional.install_rpc` consumes.
-- The net adapter reads `modenv.TheShard` / `SHARDID` / `TheWorld` /
-- `Shard_GetConnectedShards` / `Shard_IsWorldAvailable` / `SendModRPCToShard`
-- directly. AddShardModRPCHandler / GetShardModRPC come from the real sandbox;
-- engine globals are resolved DYNAMICALLY through rawget so TheWorld is read at
-- CALL time (never snapshotted as nil before the world exists).
local function build_rpc_modenv()
    local modenv = {}
    if type(AddShardModRPCHandler) == "function" then
        modenv.AddShardModRPCHandler = AddShardModRPCHandler
    end
    if type(GetShardModRPC) == "function" then
        modenv.GetShardModRPC = GetShardModRPC
    end
    if type(SendModRPCToShard) == "function" then
        modenv.SendModRPCToShard = SendModRPCToShard
    end
    if type(setmetatable) == "function" then
        setmetatable(modenv, {
            __index = function(_, key)
                return engine_global(key)
            end,
        })
    end
    return modenv
end

--------------------------------------------------------------------------
-- engine gating helpers
--------------------------------------------------------------------------

local function compat_disabled(res, module_id)
    local compat = ascension_runtime.compat
    if compat == nil or res == nil then
        return false
    end
    return compat.is_disabled(res, module_id) == true
end

--- Boss components mount when ANY boss-relevant dimension is active. Family
--- skill groups are deliberately NOT consulted: a family-off boss still keeps
--- its STATS component (the skill controller gates itself separately).
local function boss_wanted(cfg)
    if cfg == nil then
        return false
    end
    if cfg.boss_growth == true then
        return true
    end
    if cfg.multiplayer_scaling == true then
        return true
    end
    if cfg.boss_skills == true then
        return true
    end
    if cfg.bonus_rewards == true then
        return true
    end
    return false
end

--- Ordinary creatures mount only on the verified list, and only when world +
--- ordinary growth are on and the compat "growth" module was not disabled.
local function ordinary_wanted(cfg, res)
    if cfg == nil then
        return false
    end
    if cfg.world_growth ~= true or cfg.ordinary_growth ~= true then
        return false
    end
    if compat_disabled(res, "growth") then
        return false
    end
    return true
end

--- The player component mounts when any player-facing contribution is actually
--- on and its compat module was not disabled.
local function player_wanted(cfg, res)
    if cfg == nil or cfg.enabled == false then
        return false
    end
    if cfg.player_growth == true and not compat_disabled(res, "players") then
        return true
    end
    if cfg.extra_health == true and not compat_disabled(res, "players") then
        return true
    end
    if cfg.glow == true and not compat_disabled(res, "glow") then
        return true
    end
    return false
end

--------------------------------------------------------------------------
-- status / conflict notice (once, console + optional single announce)
--------------------------------------------------------------------------

local notified = false

local function announce_status_once(cfg, res)
    if notified then
        return
    end
    notified = true
    local lang = (cfg and cfg.language) or "zh"
    local loc = ascension_runtime.localization
    local compat = ascension_runtime.compat

    -- Technical diagnostics go to the CONSOLE only (never raw mod ids to players).
    for _, n in ipairs((res and res.notes) or {}) do
        print("[Ascension] compat note: " .. tostring(n))
    end

    local matched_keys = {}
    for _, m in ipairs((res and res.matched) or {}) do
        matched_keys[#matched_keys + 1] = m.key
    end
    if #matched_keys > 0 and loc ~= nil and compat ~= nil then
        local msg = loc.conflict_notice(lang, matched_keys, res.disabled or {}, compat.retained(res))
        announce(msg)
    end
    ascension_runtime.status_notice_owner = "ascension-entry"
end

--------------------------------------------------------------------------
-- install: boss / world / ordinary / player postinits
--------------------------------------------------------------------------

local MAX_JOIN_TRIES = 30

--- Bounded, private join summary. Retries until the world component is ready,
--- then uses the EXISTING World:JoinSummary (never a global broadcast).
local function deliver_join_summary(inst, tries)
    if inst == nil then
        return
    end
    tries = tries or 0
    if tries > MAX_JOIN_TRIES then
        return
    end
    local wc = world_component()
    if wc ~= nil and wc.ready == true and type(wc.JoinSummary) == "function" then
        local ok, msg = pcall(wc.JoinSummary, wc, inst)
        if ok and type(msg) == "string" and wc.optional == nil then
            -- No optional runtime means JoinSummary only produced a string; deliver
            -- it privately through the player's own talker.
            local talker = inst.components and inst.components.talker or nil
            if talker ~= nil and type(talker.Say) == "function" then
                pcall(talker.Say, talker, msg)
            end
        end
        return
    end
    if type(inst.DoTaskInTime) == "function" then
        inst:DoTaskInTime(1.0, function()
            deliver_join_summary(inst, tries + 1)
        end)
    end
end

local function attach_boss(inst, prefab)
    if not server_sim() then
        return
    end
    if inst == nil then
        return
    end
    if inst.components == nil then
        return
    end
    if inst.components.ascension_boss == nil then
        inst:AddComponent("ascension_boss")
    end
    local comp = inst.components.ascension_boss
    if comp ~= nil and comp.Setup ~= nil then
        comp:Setup(prefab)
    end
end

local function install_world(inst, cfg, res)
    if not server_sim() then
        return
    end
    if inst == nil or inst.components == nil then
        return
    end
    if inst.components.ascension_world == nil then
        inst:AddComponent("ascension_world")
    end
    local comp = inst.components.ascension_world
    if comp ~= nil and comp.OnInit ~= nil then
        comp:OnInit()
    end
    -- Status / conflict notice: once, after the world is actually ready.
    announce_status_once(cfg, res)
end

local function player_postinit(inst, cfg, res)
    if not server_sim() then
        return
    end
    if inst == nil or inst.components == nil then
        return
    end
    if player_wanted(cfg, res) then
        if inst.components.ascension_player == nil then
            inst:AddComponent("ascension_player")
        end
        local comp = inst.components.ascension_player
        if comp ~= nil and comp.OnInit ~= nil then
            comp:OnInit()
        end
    end
    -- Join summary is scheduled whenever the world is active, even if player
    -- growth itself is off.
    deliver_join_summary(inst, 0)
end

local function install_engine(cfg, res)
    if ascension_runtime.registry == nil then
        print("[Ascension] engine disabled: registry module unavailable")
        return false
    end
    if type(AddPrefabPostInit) ~= "function" then
        print("[Ascension] engine disabled: AddPrefabPostInit unavailable")
        return false
    end

    -- (1) Optional shard RPC installer: called ONCE, BEFORE the world OnInit so
    -- the adapter that the world later binds to already exists.
    if ascension_runtime.optional ~= nil and type(ascension_runtime.optional.install_rpc) == "function" then
        local modenv = build_rpc_modenv()
        ascension_runtime.optional_modenv = modenv
        local ok_opt, net = pcall(ascension_runtime.optional.install_rpc, modenv, ascension_runtime)
        if ok_opt then
            ascension_runtime.optional_net = net
        else
            ascension_runtime.optional_net_status = "failed"
            print("[Ascension] optional RPC install raised: " .. tostring(net))
        end
    end

    -- (2) Canonical summary / request handlers (kept separate from the above).
    ascension_runtime.rpc_summary, ascension_runtime.rpc_request = install_shard_rpc()
    if ascension_runtime.rpc_summary == nil and ascension_runtime.rpc_request == nil then
        print("[Ascension] note: shard summary RPC unavailable; master-only progression (not multi-shard sync)")
    end

    -- (3) Boss prefabs: ALL catalog entries (never AddPrefabPostInitAny). A
    -- family-off boss keeps its stats component; the skill controller gates
    -- itself. Non-attacking bodies degrade gracefully inside Setup.
    if boss_wanted(cfg) then
        local prefabs = ascension_runtime.registry.boss_prefabs()
        for _, prefab in ipairs(prefabs) do
            AddPrefabPostInit(prefab, function(inst)
                attach_boss(inst, prefab)
            end)
        end
    end

    -- (4) World component owns progression + shard budgets + optional runtime.
    AddPrefabPostInit("world", function(inst)
        install_world(inst, cfg, res)
    end)

    -- (5) Ordinary creatures: the explicit verified list only.
    if ordinary_wanted(cfg, res) and ascension_runtime.ordinary ~= nil then
        for _, prefab in ipairs(ascension_runtime.ordinary.PREFABS) do
            AddPrefabPostInit(prefab, function(inst)
                if not server_sim() then
                    return
                end
                ascension_runtime.ordinary.attach(inst)
            end)
        end
    end

    -- (6) Player options + bounded join summary.
    if type(AddPlayerPostInit) == "function" then
        AddPlayerPostInit(function(inst)
            player_postinit(inst, cfg, res)
        end)
    end

    return true
end

--------------------------------------------------------------------------
-- boot
--------------------------------------------------------------------------

local function boot()
    publish() -- publish the composed runtime BEFORE any component callback

    -- Read EVERY option first, then normalise ONCE.
    local cfg, notes = nil, {}
    if ascension_runtime.config ~= nil then
        local config = ascension_runtime.config
        cfg, notes = config.from_values(config.read_values(GetModConfigData))
    end

    if #missing > 0 then
        ascension_runtime.status = "degraded"
        print("[Ascension] engine DISABLED: missing modules -> " .. table.concat(missing, "; "))
        publish()
        return
    end

    -- Compat: resolve the ACTUAL enabled mod list, derive the effective config.
    local enabled_ids = enabled_mod_names()
    local compat = ascension_runtime.compat
    local res = (compat ~= nil) and compat.resolve(enabled_ids) or { disabled = {}, notes = {}, matched = {} }
    ascension_runtime.enabled_mods = enabled_ids
    ascension_runtime.compat_resolution = res
    ascension_runtime.compat_fingerprint = (compat ~= nil) and compat.fingerprint(res) or ""

    local derived = ascension_runtime.config.apply_compatibility(cfg, res)
    derived.boss_skills = false
    derived.signature = ascension_runtime.config.effective_signature(derived)
    ascension_runtime.config_requested = cfg
    ascension_runtime.config_effective = derived

    -- INERT: master off OR nothing left to do. Mount NO gameplay postinits.
    local inert = (derived.enabled == false)
        or (ascension_runtime.config ~= nil and ascension_runtime.config.is_inert(derived))
    if inert then
        ascension_runtime.status = "inert"
        print("[Ascension] config inert: no gameplay system mounted (visual prefabs still registered)")
        announce_status_once(derived, res)
        publish()
        return
    end

    -- RPC API must exist for the authoritative install to be meaningful.
    local rpc_api = (type(AddShardModRPCHandler) == "function") or (type(GetShardModRPC) == "function")
    if not rpc_api then
        ascension_runtime.status = "degraded"
        print(
            "[Ascension] engine degraded: no shard RPC API (AddShardModRPCHandler/GetShardModRPC) in this mod environment"
        )
        publish()
        return
    end

    local ok_install, result = pcall(install_engine, derived, res)
    if not ok_install then
        ascension_runtime.status = "engine-error"
        print("[Ascension] engine install raised: " .. tostring(result) .. " ; engine stays disabled")
        publish()
        return
    end
    if result == false then
        if ascension_runtime.status == "uninitialised" then
            ascension_runtime.status = "engine-disabled"
        end
    elseif ascension_runtime.status == "uninitialised" then
        ascension_runtime.status = "engine-ready"
    end

    print(
        string.format(
            "[Ascension] %s status=%s config_sig=%s compat=%s",
            ascension_runtime.VERSION,
            ascension_runtime.status,
            tostring(derived and derived.signature),
            tostring(ascension_runtime.compat_fingerprint)
        )
    )

    for _, n in ipairs(notes or {}) do
        print("[Ascension] config note: " .. n)
    end

    publish()
end

-- Clients must also load the decal prefabs (PrefabFiles above); only the
-- authoritative context installs the simulation components.
local function should_boot()
    local net = engine_global("TheNet")
    if net == nil then
        return true
    end
    local ok, result = pcall(function()
        return net:GetIsServer() or not net:IsDedicated()
    end)
    return (ok and result == true) or false
end

if should_boot() then
    local ok, err = pcall(boot)
    if not ok then
        ascension_runtime.status = "boot-error"
        print("[Ascension] boot failed: " .. tostring(err))
        publish()
    end
else
    -- Non-authoritative client: publish the composed runtime but install nothing.
    publish()
end

-- Resolve policy before loading Boss installers on both client and server.
do
    local config = ascension_runtime.config
    local cfg = config.from_values(config.read_values(GetModConfigData))
    local requested = config.apply_compatibility(cfg, ascension_runtime.compat.resolve(enabled_mod_names()))
    if requested.enabled and requested.boss_skills then
        local locale = engine_global("LOC")
        local localization = ascension_runtime.localization
        local language = GLOBAL.TheNet:IsDedicated() and requested.language
            or localization.client_lang(locale and locale.GetLocaleCode())
        localization.register_prefab_text(GLOBAL.STRINGS, language)
        local boss_api = {
            GLOBAL = GLOBAL,
            language = language,
            require = require,
            Asset = Asset,
            AddStategraphState = AddStategraphState,
            AddStategraphPostInit = AddStategraphPostInit,
            AddPrefabPostInit = AddPrefabPostInit,
            AddBrainPostInit = AddBrainPostInit,
            GetModConfigData = GetModConfigData,
            AddModRPCHandler = AddModRPCHandler,
            AddPlayerPostInit = AddPlayerPostInit,
            MOD_RPC = function()
                return MOD_RPC
            end,
            SendModRPCToServer = function(...)
                return SendModRPCToServer(...)
            end,
            ipairs = ipairs,
            AddClassPostConstruct = AddClassPostConstruct,
            pairs = pairs,
        }

        Assets, PrefabFiles = require("ascension.boss_registry").install(boss_api, Assets, PrefabFiles)
    end
end
