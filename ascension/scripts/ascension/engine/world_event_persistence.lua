-- Module: ascension.engine.world_event_persistence
-- Responsibility: Encode durable event state and classify compatible restart records.
-- Context: server
-- Exports: restore, snapshot

local settlement = require("ascension.engine.world_event_settlement")

local M = {}

function M.snapshot(runtime, version)
    local cancel = runtime.recovery.cancel
    if cancel ~= nil and cancel.id ~= runtime.coordinator.event_id then
        cancel = nil
    end
    return {
        version = version,
        enabled = runtime.enabled,
        handshake_known = runtime.handshake.known,
        coordinator = runtime.coordinator:serialize(),
        executor = runtime.executor:serialize(),
        token_highwater = runtime.token_highwater,
        pending_done = runtime.pending_done,
        last_settled = runtime.settled[#runtime.settled],
        settled = runtime.settled,
        recovery_cancel = cancel,
        prepared_id = runtime.prepared and runtime.prepared.event_id or nil,
    }
end

local function token_sequence(id)
    if type(id) == "string" then
        return tonumber(id:match("^asc%-evt%-%d+%-(%d+)$")) or 0
    end
    return 0
end

local function interrupted_executor(record, executor)
    if type(record) ~= "table" or executor.event_id == nil or executor:is_completed(executor.event_id) then
        return nil
    end
    local phase = record.phase or record.state
    if phase == "warning" or phase == "active" then
        return executor.event_id
    end
    return nil
end

local function pending_from_record(data)
    local pending = data.pending_done
    if type(pending) ~= "table" or token_sequence(pending.id) == 0 then
        return nil
    end
    return { id = pending.id, reason = pending.reason or "done" }
end

local function highwater(data, executor, pending)
    local high = math.max(
        0,
        tonumber(data.token_highwater) or 0,
        token_sequence(data.prepared_id),
        token_sequence(pending and pending.id),
        token_sequence(executor.event_id)
    )
    for _, id in ipairs(executor.completed) do
        high = math.max(high, token_sequence(id))
    end
    return high
end

--- An explicit settlement wins. An idle token carries history but does not start a new settlement.
function M.restore(data, version, coordinator, executor)
    if type(data) ~= "table" then
        return nil, "no-data"
    end
    if data.version ~= version and data.version ~= 1 then
        return nil, "version"
    end
    if type(data.coordinator) == "table" then
        coordinator:deserialize(data.coordinator)
    end
    if type(data.executor) == "table" then
        executor:deserialize(data.executor)
    end
    local interrupted = interrupted_executor(data.executor, executor)
    local pending = pending_from_record(data)
    local unfinished = interrupted or data.prepared_id
    if pending == nil and token_sequence(unfinished) > 0 then
        pending = { id = unfinished, reason = "restart-cancel" }
    end
    return {
        pending_done = pending,
        settled = settlement.restore(data.settled, data.last_settled),
        cancel = data.recovery_cancel,
        token_highwater = highwater(data, executor, pending),
        interrupted = interrupted,
    }
end

return M
