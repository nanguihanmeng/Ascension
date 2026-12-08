-- deer_proto.plan
--
-- Pure geometry for the deerclops "split ice" prototype.
--
-- Every function here is deterministic and side-effect free: no timer, engine
-- call, animation, StateGraph, effect, file or random source is touched. The
-- numbers are fixed by the nonvisual contract; callers supply origin and aim
-- and receive a fresh table. Inputs are never modified.

local Plan = {}

local DEG = math.pi / 180
local EPS = 1e-9

local OPENING_OFFSET = 0.45
local OPENING_LENGTH = 5
local OPENING_HALFWIDTH = 1.15

local CHASE_HALFWIDTH = 1.1
local CHASE = {
    { start = 0.55, length = 3.15 },
    { start = 3.7, length = 2.4 },
    { start = 6.1, length = 3.0 },
}

local SPLIT_TURN = 55
local SPLIT_HALFANGLE = 42
local SPLIT = {
    { inner = 0.9, outer = 2.7 },
    { inner = 2.7, outer = 4.7 },
    { inner = 4.7, outer = 7 },
}

-- Returns origin x/z and a normalized direction, or nil for unusable input.
local function frame(origin, aim)
    if type(origin) ~= "table" or type(aim) ~= "table" then
        return nil
    end
    if type(origin.x) ~= "number" or type(origin.z) ~= "number" then
        return nil
    end
    if type(aim.dx) ~= "number" or type(aim.dz) ~= "number" then
        return nil
    end
    local length = math.sqrt(aim.dx * aim.dx + aim.dz * aim.dz)
    if length <= EPS then
        return nil
    end
    return origin.x, origin.z, aim.dx / length, aim.dz / length
end

local function band_index(index, bands)
    if type(index) ~= "number" or index ~= math.floor(index) then
        return nil
    end
    return bands[index]
end

function Plan.opening(origin, aim)
    local ox, oz, dx, dz = frame(origin, aim)
    if not ox then
        return nil
    end
    return {
        kind = "corridor",
        x = ox + dx * OPENING_OFFSET,
        z = oz + dz * OPENING_OFFSET,
        dx = dx,
        dz = dz,
        length = OPENING_LENGTH,
        halfwidth = OPENING_HALFWIDTH,
    }
end

function Plan.chase(origin, aim, index)
    local ox, oz, dx, dz = frame(origin, aim)
    if not ox then
        return nil
    end
    local segment = band_index(index, CHASE)
    if not segment then
        return nil
    end
    return {
        kind = "corridor",
        x = ox + dx * segment.start,
        z = oz + dz * segment.start,
        dx = dx,
        dz = dz,
        length = segment.length,
        halfwidth = CHASE_HALFWIDTH,
    }
end

function Plan.split(origin, aim, side, index)
    local ox, oz, dx, dz = frame(origin, aim)
    if not ox then
        return nil
    end
    if side ~= 1 and side ~= -1 then
        return nil
    end
    local band = band_index(index, SPLIT)
    if not band then
        return nil
    end
    local turn = side * SPLIT_TURN * DEG
    local cosine, sine = math.cos(turn), math.sin(turn)
    return {
        kind = "sector",
        x = ox,
        z = oz,
        dx = dx * cosine - dz * sine,
        dz = dx * sine + dz * cosine,
        inner = band.inner,
        outer = band.outer,
        halfangle = SPLIT_HALFANGLE,
    }
end

function Plan.preview(origin, aim, branch, side)
    local lanes = {}
    if branch == "chase" then
        for index = 1, #CHASE do
            local lane = Plan.chase(origin, aim, index)
            if not lane then
                return nil
            end
            lanes[index] = lane
        end
    elseif branch == "split" then
        for index = 1, #SPLIT do
            local lane = Plan.split(origin, aim, side, index)
            if not lane then
                return nil
            end
            lanes[index] = lane
        end
    else
        return nil
    end
    return { kind = "lanes", lanes = lanes }
end

return Plan
