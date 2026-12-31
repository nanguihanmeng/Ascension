-- Module: ascension.bosses.klaus.deer_cast_adapter
-- Responsibility: Bind the current Klaus cast permission to a deer's native casting lifecycle.
-- Context: server
-- Exports: attach, dispatch, is_casting, revoke, send
-- Owns: _asc_kl_lease, _asc_kl_native_DoCast and the owned deercast event payload.

local M = {}
local RESPONSE_SECONDS = 2

function M.is_casting(deer)
    return deer
        and deer:IsValid()
        and deer.sg
        and (deer.sg.currentstate.name:sub(1, 6) == "magic_" or deer.sg.currentstate.name:sub(1, 13) == "asc_kl_magic_")
end

--- A cast already in its stategraph owns the wrapper until that state exits.
function M.revoke(lease)
    if lease == nil then
        return
    end
    lease.revoked = true
    local deer = lease.deer
    if not lease.started and deer ~= nil and deer._asc_kl_lease == lease then
        deer._asc_kl_lease = nil
    end
end

--- Mark this queued request so an expired command cannot fall through to native deercast.
function M.send(lease, now)
    local deer = lease.deer
    deer._asc_kl_lease = lease
    lease.sent = true
    lease.response_deadline = now + RESPONSE_SECONDS
    deer:PushEvent("deercast", { asc_klaus_cast = lease })
end

local function try_enter(deer, lease, controller)
    if controller == nil or lease == nil or lease.controller ~= controller then
        return false
    end
    if not controller:PermitValid(lease) or deer.sg:HasStateTag("busy") then
        return false
    end
    local targets = deer:FindCastTargets()
    if targets then
        deer.sg:GoToState("asc_kl_magic_pre", targets)
    end
    return true
end

function M.dispatch(deer, data, controller, native)
    local lease = deer._asc_kl_lease
    local requested = type(data) == "table" and data.asc_klaus_cast or nil
    if requested ~= nil then
        if requested == lease and not requested.revoked then
            try_enter(deer, lease, controller)
        end
        return
    end
    if not try_enter(deer, lease, controller) and native ~= nil then
        native.fn(deer, data)
    end
end

local function on_state_changed(deer)
    local lease = deer._asc_kl_lease
    if lease == nil then
        return
    end
    local controller = lease.controller
    if M.is_casting(deer) then
        if not lease.started then
            lease.started = true
            controller:Trace("deer-response-started", { deer = deer.GUID, state = deer.sg.currentstate.name })
        end
    elseif lease.started then
        deer._asc_kl_lease = nil
        if
            controller.active
            and controller.lease == lease
            and controller.cast == lease.cast
            and not lease.triggered
        then
            controller:CancelBranch("deer-cast-interrupted")
        end
    end
end

function M.attach(deer)
    if deer._asc_kl_native_DoCast then
        return
    end
    local original = deer.DoCast
    deer._asc_kl_native_DoCast = original
    deer.DoCast = function(entity, targets)
        local lease = entity._asc_kl_lease
        if lease then
            return lease.controller:NativeDoCast(entity, lease)
        end
        return original(entity, targets)
    end
    deer:ListenForEvent("newstate", on_state_changed)
end

return M
