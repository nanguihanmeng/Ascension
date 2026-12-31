-- Module: ascension.engine.join_summary
-- Responsibility: Deliver a ready world summary privately to a joining player.
-- Context: server
-- Exports: deliver
-- Owns: bounded join-summary retry task through delivery or retry exhaustion.

local M = {}
local MAX_JOIN_TRIES = 30

local function world_ready(world)
    return world ~= nil and world.ready == true and type(world.JoinSummary) == "function"
end

local function deliver_ready(world, inst)
    local ok, message = pcall(world.JoinSummary, world, inst)
    if not ok or type(message) ~= "string" or world.optional ~= nil then
        return
    end
    local components = inst.components
    if components == nil then
        return
    end
    local talker = components.talker
    if talker == nil or type(talker.Say) ~= "function" then
        return
    end
    pcall(talker.Say, talker, message)
end

local function retry(inst, world_component, tries)
    if type(inst.DoTaskInTime) == "function" then
        inst:DoTaskInTime(1.0, function()
            M.deliver(inst, world_component, tries + 1)
        end)
    end
end

--- Retry once per second while the world is not ready, through the last bound.
function M.deliver(inst, world_component, tries)
    if inst == nil then
        return
    end
    tries = tries or 0
    if tries > MAX_JOIN_TRIES then
        return
    end
    local world = world_component()
    if world_ready(world) then
        deliver_ready(world, inst)
        return
    end
    retry(inst, world_component, tries)
end

return M
