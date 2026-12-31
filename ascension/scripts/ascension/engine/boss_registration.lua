-- Module: ascension.engine.boss_registration
-- Responsibility: Register shared Boss states, resources and client handlers.
-- Context: shared
-- Exports: install
-- Owns: boss registration and localization status fields on ascension_runtime.

local M = {}

local function client_language(runtime, api, config, is_dedicated)
    local language = config.language
    if is_dedicated then
        return language
    end
    local locale = api.engine_global("LOC")
    local get_code = type(locale) == "table" and locale.GetLocaleCode or nil
    local ok, code = pcall(get_code)
    if ok and type(code) == "string" then
        return runtime.localization.client_lang(code)
    end
    runtime.locale_status = "fallback"
    runtime.locale_reason = "client locale unavailable; using effective config language"
    return language
end

local function prepare_strings(runtime, api)
    local strings = api.engine_global("STRINGS")
    if type(strings) ~= "table" then
        runtime.boss_registration_status = "skipped-missing-strings"
        runtime.boss_registration_reason = "Boss registration needs the engine STRINGS table"
        return nil, false
    end
    local characters = strings.CHARACTERS
    local generic = type(characters) == "table" and characters.GENERIC or nil
    local complete = type(strings.NAMES) == "table" and type(generic) == "table" and type(generic.DESCRIBE) == "table"
    if not complete then
        runtime.localization_status = "degraded"
        runtime.localization_reason = "prefab text tables unavailable"
    end
    return strings, complete
end

local function register_text(runtime, strings, complete, language)
    if not complete then
        return
    end
    local ok, err = pcall(runtime.localization.register_prefab_text, strings, language)
    if not ok then
        runtime.localization_status = "degraded"
        runtime.localization_reason = "prefab text registration failed: " .. tostring(err)
    end
end

local function tracked(fn, api)
    if type(fn) ~= "function" then
        return fn
    end
    return function(...)
        local result = fn(...)
        api.note_registration()
        return result
    end
end

local function build_boss_api(api, boss_global, language)
    return {
        GLOBAL = boss_global,
        language = language,
        require = api.require,
        Asset = api.asset,
        AddStategraphState = tracked(api.add_stategraph_state, api),
        AddStategraphPostInit = tracked(api.add_stategraph_postinit, api),
        AddPrefabPostInit = tracked(api.add_prefab, api),
        AddBrainPostInit = tracked(api.add_brain_postinit, api),
        GetModConfigData = api.get_mod_config_data,
        AddModRPCHandler = tracked(api.add_mod_rpc_handler, api),
        AddPlayerPostInit = tracked(api.add_player, api),
        MOD_RPC = function()
            return api.mod_rpc()
        end,
        SendModRPCToServer = function(...)
            return api.send_mod_rpc_to_server(...)
        end,
        ipairs = api.ipairs,
        AddClassPostConstruct = tracked(api.add_class_postconstruct, api),
        pairs = api.pairs,
    }
end

--- Register Boss resources and shared handlers after simulation setup.
function M.install(runtime, api, config, is_dedicated)
    if not config.enabled or not config.boss_skills then
        runtime.boss_registration_status = "disabled-by-effective-config"
        return false
    end
    api.set_phase("shared-boss-registration")
    local strings, complete = prepare_strings(runtime, api)
    if strings == nil then
        return false
    end
    local language = client_language(runtime, api, config, is_dedicated)
    register_text(runtime, strings, complete, language)
    local boss_api = build_boss_api(api, api.GLOBAL, language)
    local registry = api.load_boss_registry()
    local assets, prefabs = api.get_release_lists()
    assets, prefabs = registry.install(boss_api, assets, prefabs)
    api.set_release_lists(assets, prefabs)
    runtime.boss_registration_status = "registered"
    return true
end

return M
