-- Server-only geometry. The owning SG supplies actual before/after positions.
local HALF_WIDTH, MAX_TARGETS = 0.8, 6
local M = { HALF_WIDTH = HALF_WIDTH, MAX_TARGETS = MAX_TARGETS }
local EPSILON = 0.001

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function point(value)
    if
        type(value) ~= "table"
        or not finite(value.x)
        or not finite(value.z)
        or value.y ~= nil and not finite(value.y)
    then
        return
    end
    return { x = value.x, y = value.y or 0, z = value.z }
end

local function copy(value)
    return { x = value.x, y = value.y, z = value.z }
end

local function same(a, b)
    return math.abs(a.x - b.x) <= EPSILON and math.abs(a.y - b.y) <= EPSILON and math.abs(a.z - b.z) <= EPSILON
end

function M.New(plan, token, current)
    local a, b = point(plan and plan.a), point(plan and plan.b)
    assert(a ~= nil and b ~= nil and finite(plan.length) and plan.length > 0, "invalid front endpoints")
    assert(finite(plan.dx) and finite(plan.dz) and finite(plan.nx) and finite(plan.nz), "invalid front axis")
    local dx, dz, nx, nz, length = plan.dx, plan.dz, plan.nx, plan.nz, plan.length
    local half_width = plan.half_width or HALF_WIDTH
    assert(finite(half_width) and half_width > 0 and half_width <= HALF_WIDTH, "invalid front width")
    local exact_stop = plan.exact_stop == true
    assert(
        math.abs(dx * dx + dz * dz - 1) <= EPSILON
            and math.abs(nx * nx + nz * nz - 1) <= EPSILON
            and math.abs(dx * nx + dz * nz) <= EPSILON
            and same(b, { x = a.x + dx * length, y = a.y, z = a.z + dz * length }),
        "inconsistent front plan"
    )
    assert(
        type(token) == "table"
            and token.owner ~= nil
            and token.group ~= nil
            and token.generation ~= nil
            and token.round ~= nil
            and type(current) == "function",
        "invalid front ownership"
    )
    local owner, group, generation, round = token.owner, token.group, token.generation, token.round
    local last, progress, sweep, hits, taken = a, 0, nil, {}, false
    local status, coherent, ended = "moving", true, false
    local front = {}

    local function close(reason)
        status, sweep, hits, ended = reason, nil, {}, true
    end

    local function valid(candidate)
        if candidate ~= token then
            return false, "foreign-token"
        end
        if
            token.owner ~= owner
            or token.group ~= group
            or token.generation ~= generation
            or token.round ~= round
            or not current(token)
        then
            close("stale-token")
            return false, "stale-token"
        end
        return true
    end

    local function project(p)
        local x, z = p.x - a.x, p.z - a.z
        return x * dx + z * dz, x * nx + z * nz
    end

    -- Driven by the owner's bounded update (10 Hz); no tasks or world queries.
    function front:Update(candidate, before, after)
        local ok, reason = valid(candidate)
        if not ok then
            return nil, reason
        end
        sweep = nil
        if ended or status ~= "moving" then
            return nil, status
        end
        local old, new = point(before), point(after)
        local along, lateral
        if new ~= nil then
            along, lateral = project(new)
        end
        if
            old == nil
            or new == nil
            or not same(old, last)
            or math.abs(lateral) > EPSILON
            or math.abs(new.y - a.y) > EPSILON
            or along < progress - EPSILON
        then
            coherent = false
            close("incoherent-motion")
            return nil, status
        end
        last = new
        local reached = along >= length or exact_stop and same(new, b)
        local nextprogress = math.max(progress, math.min(length, along))
        if nextprogress > progress then
            sweep = { first = progress, last = nextprogress }
        end
        progress = nextprogress
        if reached then
            status = "arrived"
        end
        return {
            first = sweep and sweep.first or progress,
            last = progress,
            arrived = reached,
            coherent = true,
        }
    end

    function front:Contact(candidate, value)
        if not valid(candidate) or sweep == nil then
            return false
        end
        local p = point(value)
        if p == nil or math.abs(p.y - a.y) > 0.22 then
            return false
        end
        local along, lateral = project(p)
        -- Later sweeps exclude their old boundary: passed ground is already safe.
        return (along > sweep.first or sweep.first == 0 and along == 0)
            and along <= sweep.last
            and math.abs(lateral) <= half_width
    end

    function front:Claim(candidate, victim, value)
        if victim == nil or hits[victim] or not self:Contact(candidate, value) then
            return false
        end
        hits[victim] = true
        return true
    end

    -- At most six registered participants; caller retains native combat eligibility.
    function front:Select(candidate, people, position)
        if not valid(candidate) then
            return
        end
        if #people > MAX_TARGETS then
            return nil, "participant-limit"
        end
        local selected, seen = {}, {}
        for _, victim in ipairs(people) do
            if not seen[victim] and not hits[victim] and self:Contact(candidate, position(victim)) then
                selected[#selected + 1], seen[victim] = victim, true
            end
        end
        return selected
    end

    function front:TakeArrival(candidate)
        if not valid(candidate) or ended or status ~= "arrived" or taken then
            return
        end
        taken, sweep = true, nil
        return copy(b)
    end

    function front:Finish(candidate, reason)
        -- Detached cleanup must still be possible, but another token cannot close it.
        if candidate ~= token then
            return false
        end
        if ended then
            return false
        end
        close(reason or "cancelled")
        return true
    end

    function front:Snapshot(candidate)
        if not valid(candidate) then
            return
        end
        return {
            progress = progress,
            last = copy(last),
            coherent = coherent,
            status = status,
            arrived = not ended and status == "arrived",
            arrival_taken = taken,
        }
    end

    return front
end

return M
