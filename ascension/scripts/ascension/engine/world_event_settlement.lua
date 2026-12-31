-- Module: ascension.engine.world_event_settlement
-- Responsibility: Settle an event only after its assigned shard has cleared it.
-- Context: server
-- Exports: cancel, clear, confirm, receive_done, reconcile, restore
-- Owns: pending_done, settlement_next, and the bounded per-shard settled receipts.

local M = {}
local RECEIPT_LIMIT = 64
local RETRY_SECONDS = 5

local function send(runtime, shard, channel, version, id, reason)
    if runtime.net ~= nil and runtime.net:send_ready() then
        if reason ~= nil then
            runtime.net:broadcast(shard, channel, version, id, reason)
        else
            runtime.net:broadcast(shard, channel, version, id)
        end
    end
end

local function terminal(executor)
    return executor.state == "done" or executor.state == "cancelled"
end

local function record_finish(runtime, executor)
    if terminal(executor) and executor.event_id ~= nil then
        runtime.last_finished = { id = executor.event_id, reason = executor.end_reason or "done" }
        runtime.pending_done = runtime.pending_done or runtime.last_finished
        runtime.opt_in = {}
        runtime.warned = {}
    end
end

--- Local cleanup completes synchronously before the cave may send done.
function M.reconcile(runtime, version)
    local executor = runtime.executor
    record_finish(runtime, executor)
    local done = runtime.pending_done
    if done == nil then
        return
    end
    if runtime.is_master then
        if tostring(runtime.coordinator.shard) == runtime.shard_id then
            runtime.coordinator:finish(done.id, done.reason)
        end
        executor:reset()
        runtime.pending_done = nil
        return
    end
    local now = runtime.now()
    if runtime.settlement_next ~= nil and now < runtime.settlement_next then
        return
    end
    if runtime:peer_ok(runtime.master_id) then
        runtime.settlement_next = now + RETRY_SECONDS
        send(runtime, runtime.master_id, "done", version, done.id, done.reason)
    end
end

--- Clear a tracked local event and retain its receipt for delivery after reconnect.
function M.clear(runtime, version, id, reason)
    if runtime.pending_done ~= nil then
        return false, "settlement-pending"
    end
    local executor = runtime.executor
    if executor.event_id == id then
        executor:cancel(reason)
    end
    if runtime.prepared ~= nil and runtime.prepared.event_id == id then
        runtime.prepared = nil
    end
    runtime.pending_done = { id = id, reason = reason }
    runtime.settlement_next = nil
    M.reconcile(runtime, version)
    return true
end

--- A canonical cancellation of an unseen token fences it before replying.
function M.cancel(runtime, version, id, reason)
    if type(id) ~= "string" then
        return false, "no-id"
    end
    local seq = tonumber(id:match("^asc%-evt%-%d+%-(%d+)$"))
    if seq == nil then
        return false, "malformed-token"
    end
    runtime.token_highwater = math.max(runtime.token_highwater, seq)
    local done = runtime.pending_done
    if done ~= nil and done.id == id then
        M.reconcile(runtime, version)
        return true
    end
    if runtime.executor.event_id == id or (runtime.prepared ~= nil and runtime.prepared.event_id == id) then
        return M.clear(runtime, version, id, reason)
    end
    send(runtime, runtime.master_id, "done", version, id, reason)
    return true
end

local function remove_receipt(receipts, shard)
    for index, row in ipairs(receipts) do
        if row.shard == shard then
            return table.remove(receipts, index)
        end
    end
end

local function already_settled(receipts, shard, id)
    for _, row in ipairs(receipts) do
        if row.shard == shard and row.id == id then
            return true
        end
    end
    return false
end

--- Only the matching owner and token release the slot. Duplicate receipts just get a reply.
function M.receive_done(runtime, version, shard, id, reason)
    if shard == nil then
        return false, "wrong-shard"
    end
    shard = tostring(shard)
    local coordinator, receipts = runtime.coordinator, runtime.settled
    -- A lost ACK can leave the cave waiting after the master retired its pending token.
    -- Reply to that shard without finishing or changing the current slot.
    local retired = type(id) == "string" and id ~= coordinator.event_id and coordinator:is_tombstoned(id)
    if retired or already_settled(receipts, shard, id) then
        send(runtime, shard, "settled", version, id)
        return true
    end
    if shard ~= tostring(coordinator.shard) then
        runtime.stats.refused_packets = runtime.stats.refused_packets + 1
        return false, "wrong-shard"
    end
    local ok, why = coordinator:finish(id, reason)
    if ok then
        remove_receipt(receipts, shard)
        if #receipts == RECEIPT_LIMIT then
            table.remove(receipts, 1)
        end
        receipts[#receipts + 1] = { id = id, shard = shard }
        send(runtime, shard, "settled", version, id)
    end
    return ok, why
end

--- Clear only the acknowledged settlement, leaving any other preparations intact.
function M.confirm(runtime, id)
    if runtime.pending_done == nil or runtime.pending_done.id ~= id then
        return false, "mismatch"
    end
    if runtime.executor.event_id == id then
        runtime.executor:reset()
    end
    runtime.pending_done, runtime.settlement_next = nil, nil
    if runtime.prepared ~= nil and runtime.prepared.event_id == id then
        runtime.prepared = nil
    end
    return true
end

--- Read the bounded history or one legacy per-shard receipt.
function M.restore(rows, legacy)
    local receipts = {}
    if type(rows) ~= "table" then
        rows = { legacy }
    end
    for index = 1, math.min(#rows, RECEIPT_LIMIT) do
        local row = rows[index]
        if type(row) == "table" and type(row.id) == "string" and type(row.shard) == "string" then
            remove_receipt(receipts, row.shard)
            receipts[#receipts + 1] = { id = row.id, shard = row.shard }
        end
    end
    return receipts
end

return M
