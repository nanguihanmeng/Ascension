-- Module: ascension.engine.shard_registration
-- Responsibility: Register optional and canonical shard RPC channels.
-- Context: server
-- Exports: install
-- Owns: rpc_summary, rpc_request, shard_rpc_status and optional shard registration state.

local M = {}

local CANONICAL_CHANNELS = {
    {
        name = "summary",
        handler = "OnShardSummary",
        failure = "[Ascension] shard summary RPC handler registration failed: ",
    },
    {
        name = "request",
        handler = "OnShardRequest",
        failure = "[Ascension] shard request RPC handler registration failed; late-join handshake disabled: ",
    },
}

local function world_handler(api, method)
    return function(shardid, ...)
        local world = api.world_component()
        if world ~= nil and world[method] ~= nil then
            world[method](world, shardid, ...)
        end
    end
end

local function resolve_id(api, channel, registered)
    if not registered then
        return nil
    end
    local ok, rpc = pcall(api.get_shard, api.namespace, channel)
    if ok then
        return rpc
    end
    return nil
end

local function install_canonical(api)
    if type(api.add_shard) ~= "function" or type(api.get_shard) ~= "function" then
        return nil, nil
    end

    local registered, errors = {}, {}
    for index, channel in ipairs(CANONICAL_CHANNELS) do
        registered[index], errors[index] =
            pcall(api.add_shard, api.namespace, channel.name, world_handler(api, channel.handler))
    end
    for _, ok in ipairs(registered) do
        if ok then
            api.note_registration()
        end
    end
    for index, channel in ipairs(CANONICAL_CHANNELS) do
        if not registered[index] then
            api.print(channel.failure .. tostring(errors[index]))
        end
    end

    local ids = {}
    for index, channel in ipairs(CANONICAL_CHANNELS) do
        ids[index] = resolve_id(api, channel.name, registered[index])
    end
    return ids[1], ids[2]
end

local function optional_environment(api)
    local environment = {
        GetShardModRPC = api.get_shard,
        SendModRPCToShard = api.send_shard,
    }
    if type(api.add_shard) == "function" then
        environment.AddShardModRPCHandler = function(...)
            local result = api.add_shard(...)
            api.note_registration()
            return result
        end
    end
    -- A restricted mod environment can still expose the three native Shard RPC functions.
    if type(api.setmetatable) ~= "function" then
        return environment
    end
    return api.setmetatable(environment, {
        __index = function(_, key)
            return api.engine_global(key)
        end,
    })
end

local function install_optional(runtime, api)
    api.set_phase("optional-shard-rpc")
    if runtime.optional == nil or type(runtime.optional.install_rpc) ~= "function" then
        return
    end
    local environment = optional_environment(api)
    runtime.optional_modenv = environment
    local before = runtime.completed_registrations
    local ok, result = pcall(runtime.optional.install_rpc, environment, runtime)
    if ok then
        runtime.optional_net = result
    else
        runtime.optional_net_status = "failed"
        runtime.optional_net_failure_reason = tostring(result)
        runtime.optional_net_registrations_may_be_partial = runtime.completed_registrations > before
        api.print("[Ascension] optional RPC install raised: " .. tostring(result))
    end
end

local function update_status(runtime, api)
    local send_available = type(api.send_shard) == "function"
    local canonical_ready = runtime.rpc_summary ~= nil and runtime.rpc_request ~= nil
    if canonical_ready and send_available then
        runtime.shard_rpc_status = "ready"
    elseif type(api.add_shard) == "function" or type(api.get_shard) == "function" or send_available then
        runtime.shard_rpc_status = "degraded"
    else
        runtime.shard_rpc_status = "unavailable"
    end
    if runtime.rpc_summary == nil and runtime.rpc_request == nil then
        api.print("[Ascension] note: shard summary RPC unavailable; master-only progression (not multi-shard sync)")
    end
end

--- Register seven optional channels, then the two canonical channels.
function M.install(runtime, api)
    install_optional(runtime, api)
    api.set_phase("canonical-shard-rpc")
    runtime.rpc_summary, runtime.rpc_request = install_canonical(api)
    update_status(runtime, api)
end

return M
