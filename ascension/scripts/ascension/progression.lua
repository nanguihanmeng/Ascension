-- Ascension pure-Lua module: seven-stage world progression.
-- Lua 5.1 compatible. No engine dependency. Pure functions only.
--
-- Owns: forward growth interpolation, reverse (inverse) interpolation with
-- floor + boundary tolerance, stage lookup, five-day old-world adoption, and
-- the split between the world's real stage and the Mod's adopted mechanic stage.

local C = require("ascension.constants")

local M = {}

local EPS = C.EPS
local ANCHORS = C.ANCHORS
local STAGES = C.STAGES

local function clamp(x, lo, hi)
    if x < lo then
        return lo
    end
    if x > hi then
        return hi
    end
    return x
end
M.clamp = clamp

-- Snap a value to `target` when within EPS, killing anchor float error.
local function snap(v, target)
    if math.abs(v - target) <= EPS then
        return target
    end
    return v
end

--- Forward curve: growth progress g for a world day.
-- D <= 20 -> 0 ; D >= 1000 -> 1 ; piecewise linear between anchors.
function M.growth(day)
    if type(day) ~= "number" then
        return nil
    end
    local first = ANCHORS[1]
    local last = ANCHORS[#ANCHORS]
    if day <= first[1] then
        return 0
    end
    if day >= last[1] then
        return 1
    end
    for i = 1, #ANCHORS - 1 do
        local d0, g0 = ANCHORS[i][1], ANCHORS[i][2]
        local d1, g1 = ANCHORS[i + 1][1], ANCHORS[i + 1][2]
        if day >= d0 and day <= d1 then
            if math.abs(day - d0) <= EPS then
                return g0
            end
            if math.abs(day - d1) <= EPS then
                return g1
            end
            local g = g0 + (g1 - g0) * (day - d0) / (d1 - d0)
            return snap(g, g0), nil
        end
    end
    return nil
end

--- Reverse (inverse) curve: fractional world day whose growth equals g.
-- Returns nil for out-of-range g.
function M.day_for_growth(g)
    if type(g) ~= "number" then
        return nil
    end
    local first = ANCHORS[1]
    local last = ANCHORS[#ANCHORS]
    if g <= 0 then
        return first[1]
    end
    if g >= 1 then
        return last[1]
    end
    for i = 1, #ANCHORS - 1 do
        local d0, g0 = ANCHORS[i][1], ANCHORS[i][2]
        local d1, g1 = ANCHORS[i + 1][1], ANCHORS[i + 1][2]
        if g >= g0 - EPS and g <= g1 + EPS then
            if math.abs(g - g0) <= EPS then
                return d0
            end
            if math.abs(g - g1) <= EPS then
                return d1
            end
            return d0 + (g - g0) * (d1 - d0) / (g1 - g0)
        end
    end
    return nil
end

--- Reverse curve, floored, with boundary tolerance so an exact anchor is never
-- rounded into the previous stage. Never later than the real world day.
function M.floor_day_for_growth(g)
    local d = M.day_for_growth(g)
    if d == nil then
        return nil
    end
    return math.floor(d + EPS)
end

--- Stage index (1..7) for a world day. Integer or fractional days both accepted.
-- Clamps days <= 0 to W1; days beyond 1000 remain W7.
function M.stage_index(day)
    if type(day) ~= "number" then
        return nil
    end
    if day <= STAGES[1].first then
        return 1
    end
    for i = 1, C.STAGE_COUNT do
        local s = STAGES[i]
        local last = (i == C.STAGE_COUNT) and math.huge or s.last
        if day <= last then
            return i
        end
    end
    return C.STAGE_COUNT
end

function M.stage_of(day)
    local i = M.stage_index(day)
    return i and STAGES[i] or nil
end

function M.stage_by_index(i)
    return STAGES[i]
end

--- Inclusive {first,last} day bounds for a stage index.
function M.stage_bounds(i)
    local s = STAGES[i]
    if s == nil then
        return nil
    end
    return s.first, s.last
end

--- World-stage growth progress (no adoption applied).
function M.world_growth(day)
    return M.growth(day)
end

--- Old-world adoption factor: ramp from 0 to 1 over ADOPTION_DAYS world days.
function M.adoption_factor(elapsed_days, adoption_days)
    local window = adoption_days or C.ADOPTION_DAYS
    if window <= 0 then
        return 1
    end
    return clamp((elapsed_days or 0) / window, 0, 1)
end

--- Effective growth during adoption: g_effective = g(D) * clamp(elapsed/window).
function M.effective_growth(day, elapsed_days, adoption_days)
    local g = M.growth(day)
    if g == nil then
        return nil
    end
    return g * M.adoption_factor(elapsed_days, adoption_days)
end

--- The equivalent "adopted" world day: floor of the inverse of effective growth,
-- clamped so it is never later than the real world day and never below day 1.
function M.adopted_day(day, elapsed_days, adoption_days)
    local window = adoption_days or C.ADOPTION_DAYS
    if window <= 0 or (elapsed_days or 0) >= window - EPS then
        return math.floor(day + EPS)
    end
    local ge = M.effective_growth(day, elapsed_days, window)
    if ge == nil then
        return nil
    end
    local d = M.floor_day_for_growth(ge) or 1
    if d < 1 then
        d = 1
    end
    if d > day then
        d = math.floor(day + EPS)
    end
    return d
end

--- The mechanic stage the Mod may currently use (after adoption).
-- g_effective = 0 is treated as W1.
function M.mechanics_stage(day, elapsed_days, adoption_days)
    local d = M.adopted_day(day, elapsed_days, adoption_days)
    if d == nil then
        return nil
    end
    return M.stage_index(d)
end

--- Full progression snapshot for one (day, adoption) input.
function M.describe(day, elapsed_days, adoption_days)
    return {
        day = day,
        world_growth = M.growth(day),
        world_stage = M.stage_index(day),
        adoption_factor = M.adoption_factor(elapsed_days, adoption_days),
        effective_growth = M.effective_growth(day, elapsed_days, adoption_days),
        adopted_day = M.adopted_day(day, elapsed_days, adoption_days),
        mechanics_stage = M.mechanics_stage(day, elapsed_days, adoption_days),
    }
end

--- Official-use helper: convert a 1-based UI day to an internal day index.
-- Kept explicit because UI day 1 must map to internal day 1, never 0.
function M.from_ui_day(ui_day)
    if ui_day == nil then
        return nil
    end
    return ui_day
end

return M
