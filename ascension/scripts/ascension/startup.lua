-- Module: ascension.startup
-- Responsibility: Resolve runtime policy and coordinate startup registrations.
-- Context: shared
-- Exports: start
-- Owns: startup phase, config snapshots, registration counts and final runtime status.

local M = {}

local function note_registration(runtime)
    runtime.completed_registrations = runtime.completed_registrations + 1
    local phase = runtime.install_phase or "unlabelled"
    local counts = runtime.registration_counts
    counts[phase] = (counts[phase] or 0) + 1
end

local function enabled_mod_names(api)
    local manager = api.engine_global("ModManager")
    if manager == nil or type(manager.GetEnabledModNames) ~= "function" then
        return {}
    end
    local ok, names = pcall(manager.GetEnabledModNames, manager)
    return ok and type(names) == "table" and names or {}
end

local function resolve_runtime_config(runtime, api)
    local config = runtime.config
    local requested, notes = config.from_values(config.read_values(api.get_mod_config_data))
    local enabled_ids = enabled_mod_names(api)
    local compat = runtime.compat
    local resolution = compat ~= nil and compat.resolve(enabled_ids) or { disabled = {}, notes = {}, matched = {} }
    local effective = config.apply_compatibility(requested, resolution)
    runtime.enabled_mods = enabled_ids
    runtime.compat_resolution = resolution
    runtime.compat_fingerprint = compat ~= nil and compat.fingerprint(resolution) or ""
    runtime.config_requested = requested
    runtime.config_effective = effective
    return effective, resolution, notes
end

local function network_identity(runtime, api)
    runtime.install_phase = "network-identity"
    local net = api.engine_global("TheNet")
    if net == nil or type(net.GetIsServer) ~= "function" then
        return nil, nil, "TheNet:GetIsServer unavailable"
    end
    local ok, is_server = pcall(net.GetIsServer, net)
    if not ok or type(is_server) ~= "boolean" then
        return nil, nil, "TheNet:GetIsServer failed or returned a non-boolean value"
    end
    local is_dedicated = false
    if type(net.IsDedicated) == "function" then
        local dedicated_ok, value = pcall(net.IsDedicated, net)
        is_dedicated = dedicated_ok and type(value) == "boolean" and value or false
    end
    return is_server, is_dedicated, nil
end

local function announce(api, message)
    local net = api.engine_global("TheNet")
    if net ~= nil and type(net.Announce) == "function" then
        local ok = pcall(net.Announce, net, message)
        if ok then
            return true
        end
    end
    api.print("[Ascension] " .. tostring(message))
    return false
end

local function print_compat_notes(api, resolution)
    for _, note in ipairs((resolution and resolution.notes) or {}) do
        api.print("[Ascension] compat note: " .. tostring(note))
    end
end

local function matched_keys(resolution)
    local matched = {}
    for _, item in ipairs((resolution and resolution.matched) or {}) do
        matched[#matched + 1] = item.key
    end
    return matched
end

local function announce_conflicts(runtime, api, language, resolution, matched)
    if #matched == 0 then
        return
    end
    local localization, compat = runtime.localization, runtime.compat
    if localization == nil or compat == nil then
        return
    end
    local message =
        localization.conflict_notice(language, matched, resolution.disabled or {}, compat.retained(resolution))
    announce(api, message)
end

local function announce_status(runtime, api, config, resolution)
    local language = (config and config.language) or "zh"
    print_compat_notes(api, resolution)
    announce_conflicts(runtime, api, language, resolution, matched_keys(resolution))
    runtime.status_notice_owner = "ascension-entry"
end

local function record_install_error(runtime, api, phase, err)
    runtime.install_phase = phase or runtime.install_phase or "unknown"
    runtime.status = "engine-error"
    runtime.failure_reason = tostring(err)
    runtime.failure_phase = runtime.install_phase
    runtime.registrations_may_be_partial = runtime.completed_registrations > 0
    local detail = runtime.registrations_may_be_partial and "; prior registrations may remain: "
        or "; no completed registration call: "
    api.print("[Ascension] install failed during " .. tostring(runtime.install_phase) .. detail .. tostring(err))
    api.publish()
end

local function stop_for_missing(runtime, api, missing)
    if #missing == 0 then
        return false
    end
    runtime.status = "degraded"
    runtime.install_phase = "module-load"
    runtime.failure_reason = "missing modules: " .. table.concat(missing, "; ")
    api.print("[Ascension] engine DISABLED: " .. runtime.failure_reason)
    api.publish()
    return true
end

local function config_is_inert(runtime, api, config, resolution, is_server)
    if config.enabled ~= false and not runtime.config.is_inert(config) then
        return false
    end
    runtime.status = "inert"
    runtime.install_phase = "config-gate"
    api.print("[Ascension] config inert: no gameplay system mounted (visual prefabs still registered)")
    if is_server then
        api.announce_status_once(config, resolution)
    end
    api.publish()
    return true
end

local function prepare(runtime, api, missing)
    api.publish()
    if stop_for_missing(runtime, api, missing) then
        return false
    end
    runtime.install_phase = "configuration-resolution"
    local config, resolution, notes = resolve_runtime_config(runtime, api)
    api.publish()
    local is_server, is_dedicated, identity_error = network_identity(runtime, api)
    if identity_error ~= nil then
        runtime.status = "engine-disabled"
        runtime.failure_reason = identity_error
        api.print("[Ascension] engine DISABLED: " .. identity_error)
        api.publish()
        return false
    end
    runtime.network_role = {
        is_server = is_server,
        is_dedicated = is_dedicated,
        simulation = is_server and "authoritative" or "client",
    }
    if config_is_inert(runtime, api, config, resolution, is_server) then
        return false
    end
    return true, config, resolution, notes, is_server, is_dedicated
end

local function install_simulation(runtime, api, config, resolution, is_server)
    if not is_server then
        runtime.simulation_status = "client-skipped"
        return true
    end
    local ok, result = pcall(api.modules.simulation_registration.install, runtime, api, config, resolution)
    if not ok then
        record_install_error(runtime, api, runtime.install_phase, result)
        return false
    end
    if result == false then
        runtime.status = "engine-disabled"
        runtime.failure_reason = "simulation registration API unavailable"
        api.publish()
        return false
    end
    runtime.simulation_status = "installed"
    return true
end

local function install_bosses(runtime, api, config, is_dedicated)
    local ok, result = pcall(api.modules.boss_registration.install, runtime, api, config, is_dedicated)
    if not ok then
        record_install_error(runtime, api, runtime.install_phase, result)
    end
end

local function degradation_reasons(runtime, is_server)
    local reasons = {}
    if is_server and runtime.shard_rpc_status ~= "ready" then
        reasons[#reasons + 1] = "shard RPC unavailable; local simulation remains installed"
    end
    if runtime.optional_net_status == "failed" then
        reasons[#reasons + 1] = "optional shard RPC installer failed"
    end
    if runtime.localization_status == "degraded" then
        reasons[#reasons + 1] = runtime.localization_reason
    end
    if runtime.boss_registration_reason ~= nil then
        reasons[#reasons + 1] = runtime.boss_registration_reason
    end
    if runtime.locale_status == "fallback" then
        reasons[#reasons + 1] = runtime.locale_reason
    end
    return reasons
end

local function finish(runtime, api, config, notes, is_server)
    local reasons = degradation_reasons(runtime, is_server)
    if #reasons > 0 then
        runtime.status = "degraded"
        runtime.degradation_reason = table.concat(reasons, "; ")
    else
        runtime.status = is_server and "engine-ready" or "client-ready"
    end
    runtime.install_phase = "complete"
    api.print(
        api.string.format(
            "[Ascension] %s status=%s config_sig=%s compat=%s",
            runtime.VERSION,
            runtime.status,
            tostring(config and config.signature),
            tostring(runtime.compat_fingerprint)
        )
    )
    for _, note in ipairs(notes or {}) do
        api.print("[Ascension] config note: " .. note)
    end
    if runtime.degradation_reason ~= nil then
        api.print("[Ascension] " .. runtime.degradation_reason)
    end
    api.publish()
end

local function boot(runtime, api, missing)
    local ready, config, resolution, notes, is_server, is_dedicated = prepare(runtime, api, missing)
    if not ready then
        return
    end
    if not install_simulation(runtime, api, config, resolution, is_server) then
        return
    end
    install_bosses(runtime, api, config, is_dedicated)
    if runtime.status == "engine-error" then
        return
    end
    finish(runtime, api, config, notes, is_server)
end

--- Publish initial state, then run the guarded startup sequence once.
function M.start(runtime, api, missing)
    local notice_sent = false
    api.set_phase = function(phase)
        runtime.install_phase = phase
    end
    api.note_registration = function()
        note_registration(runtime)
    end
    api.announce_status_once = function(config, resolution)
        if not notice_sent then
            notice_sent = true
            announce_status(runtime, api, config, resolution)
        end
    end
    local ok, err = pcall(boot, runtime, api, missing)
    if not ok then
        record_install_error(runtime, api, runtime.install_phase or "boot", err)
    end
    return runtime
end

return M
