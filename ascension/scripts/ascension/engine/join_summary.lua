-- Module: ascension.engine.join_summary
-- Responsibility: Deliver the confirmed world summary once after a joining player's HUD activation.
-- Context: server
-- Exports: attach
-- Owns: per-player registration, native readiness listener, and bounded summary retry.

local M = {}
local READY_EVENT = "ms_skilltreeinitialized"
local MAX_RETRIES = 30
local attached = setmetatable({}, { __mode = "k" })

local function try_send(inst, world_component)
    local world = world_component()
    if world == nil or world.ready ~= true then
        return false, "world-not-ready"
    end
    local talker = inst.components and inst.components.talker
    if talker == nil or type(talker.Say) ~= "function" then
        return false, "talker-not-ready"
    end
    local ok, message = pcall(world.JoinSummary, world, inst)
    if not ok then
        return true, "summary-error"
    end
    if type(message) ~= "string" then
        return false, "canonical-summary-not-ready"
    end
    if not pcall(talker.Say, talker, message) then
        return true, "talker-error"
    end
    return true
end

local function complete(inst, state)
    state.closed = true
    if state.task ~= nil then
        state.task:Cancel()
        state.task = nil
    end
    inst:RemoveEventCallback("onremove", state.on_remove)
    inst:RemoveEventCallback(READY_EVENT, state.on_ready)
end

local function schedule(inst, state, delay)
    state.task = inst:DoTaskInTime(delay, function(player)
        state.task = nil
        local done, reason = try_send(player, state.world_component)
        if not done and state.retries < MAX_RETRIES then
            state.retries = state.retries + 1
            schedule(player, state, 1)
            return
        end
        complete(player, state)
        if reason ~= nil and state.log ~= nil then
            state.log("[Ascension] join summary: " .. reason)
        end
    end)
end

--- Attach during player prefab initialization so the server receives native HUD readiness.
function M.attach(inst, world_component, log)
    if
        inst == nil
        or attached[inst]
        or type(inst.ListenForEvent) ~= "function"
        or type(inst.DoTaskInTime) ~= "function"
    then
        return
    end
    attached[inst] = true
    local state = { world_component = world_component, log = log, retries = 0 }
    state.on_remove = function(player)
        complete(player, state)
    end
    state.on_ready = function(player)
        if state.closed or state.activated then
            return
        end
        state.activated = true
        player:RemoveEventCallback(READY_EVENT, state.on_ready)
        schedule(player, state, 0)
    end
    inst:ListenForEvent(READY_EVENT, state.on_ready)
    inst:ListenForEvent("onremove", state.on_remove)
end

return M
