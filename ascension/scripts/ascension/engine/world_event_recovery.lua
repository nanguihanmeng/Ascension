-- Module: ascension.engine.world_event_recovery
-- Responsibility: Revoke a remote event's start permission after sustained shard loss.
-- Context: server
-- Exports: begin_cave, can_commit, restore, tick, update_cave
-- Owns: recovery observation, durable cancellation intent, and master retry timing.

local settlement = require("ascension.engine.world_event_settlement")

local M = {}
local OUTAGE_SECONDS = 30
local RETRY_SECONDS = 5
local LOSS = "shard-disconnected"
local RESTART = "restart-cancel"

local function recovery_time(runtime, now)
    local clock = runtime.engine.recovery_now
    if type(clock) == "function" then
        return clock()
    end
    return now
end

local function expired(recovery, id, online, now)
    if recovery.id ~= id then
        recovery.id, recovery.offline_since = id, nil
    end
    local since = recovery.offline_since
    if since ~= nil and now - since >= OUTAGE_SECONDS then
        return true
    end
    if online then
        recovery.offline_since = nil
    else
        recovery.offline_since = since or now
    end
    return false
end

local function observe_master(runtime, now)
    local coordinator = runtime.coordinator
    local recovery = runtime.recovery
    local id, shard = coordinator.event_id, tostring(coordinator.shard)
    local cancel = recovery.cancel
    if cancel ~= nil and (cancel.id ~= id or cancel.shard ~= shard) then
        recovery.cancel = nil
    end
    if id == nil or shard == runtime.shard_id or recovery.cancel ~= nil or coordinator.state ~= "running" then
        return
    end
    if expired(recovery, id, runtime:peer_ok(shard), recovery_time(runtime, now)) then
        recovery.cancel = { id = id, shard = shard, reason = LOSS }
        runtime.protocol_next = nil
    end
end

--- The ACK handler and scheduled retries share the same revocation check.
function M.can_commit(runtime, now)
    observe_master(runtime, now)
    return runtime.recovery.cancel == nil
end

local function cave_token(runtime)
    local executor = runtime.executor
    if executor.state == "warning" or executor.state == "active" then
        return executor.event_id
    end
    return runtime.prepared and runtime.prepared.event_id or nil
end

--- Bind the first observation to this preparation, before a native pause is possible.
function M.begin_cave(runtime, id, now)
    local recovery = runtime.recovery
    recovery.id, recovery.offline_since = id, nil
    recovery.last_sample = recovery_time(runtime, now)
end

local function cave_expired(runtime, id, online, now)
    local recovery = runtime.recovery
    local age = recovery_time(runtime, now)
    local real_clock = type(runtime.engine.recovery_now) == "function"
    local previous = recovery.id == id and recovery.last_sample or age
    recovery.last_sample = age
    -- DST can pause the cave with its last READY flag still visible. Permission
    -- expires if observation itself is absent for 30 real seconds.
    if real_clock and age - previous >= OUTAGE_SECONDS then
        return true
    end
    return expired(recovery, id, online, age)
end

--- Also called before a packet can activate or acknowledge the old preparation.
function M.update_cave(runtime, now, version)
    local id = cave_token(runtime)
    local online = runtime:peer_ok(runtime.master_id)
    if id ~= nil and cave_expired(runtime, id, online, now) then
        settlement.clear(runtime, version, id, LOSS)
        return false, LOSS
    end
    if not online then
        return false, "peer-down"
    end
    return true
end

local function send_cancel(runtime, now, cancel, version)
    if cancel.shard == runtime.shard_id then
        runtime.executor:cancel(cancel.reason)
        runtime.coordinator:finish(cancel.id, cancel.reason)
    elseif runtime.net ~= nil and runtime:peer_ok(cancel.shard) then
        runtime.protocol_next = now + RETRY_SECONDS
        runtime.net:broadcast(cancel.shard, "cancel", version, cancel.id, cancel.reason)
    end
end

--- Check availability every world update. Network retries retain their existing cadence.
function M.tick(runtime, now, version)
    observe_master(runtime, now)
    if runtime.protocol_next ~= nil and now < runtime.protocol_next then
        return
    end
    local cancel = runtime.recovery.cancel
    if cancel ~= nil then
        send_cancel(runtime, now, cancel, version)
    else
        runtime:send_commit()
    end
end

--- Legacy snapshots resume unresolved slots as a restart cancellation.
function M.restore(runtime, saved)
    runtime.recovery = {}
    local coordinator = runtime.coordinator
    if not runtime.is_master or coordinator.event_id == nil then
        return
    end
    local shard = tostring(coordinator.shard)
    local reason = RESTART
    if
        type(saved) == "table"
        and saved.id == coordinator.event_id
        and saved.shard == shard
        and saved.reason == LOSS
    then
        reason = LOSS
    end
    runtime.recovery.cancel = { id = coordinator.event_id, shard = shard, reason = reason }
end

return M
